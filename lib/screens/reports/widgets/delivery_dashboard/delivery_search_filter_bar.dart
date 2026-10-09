import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../widgets/common/quick_date_range_selector.dart';

class DeliverySearchFilterBar extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;

  final String selectedStatusFilter; // 'ALL', 'PENDING', 'SHIPPING', 'COMPLETED'
  final ValueChanged<String> onStatusFilterChanged;
  final int totalCount;
  final int pendingCount;
  final int shippingCount;
  final int completedCount;

  final DateTime startDate;
  final DateTime endDate;
  final VoidCallback onPickStartDate;
  final VoidCallback onPickEndDate;
  final ValueChanged<DateTimeRange> onDateRangeChanged;

  final String? selectedVehicle;
  final Map<String, int> countByVehicle;
  final List<Map<String, dynamic>> allVehicles;
  final void Function(String?) onVehicleSelected;

  const DeliverySearchFilterBar({
    super.key,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.selectedStatusFilter,
    required this.onStatusFilterChanged,
    required this.totalCount,
    required this.pendingCount,
    required this.shippingCount,
    required this.completedCount,
    required this.startDate,
    required this.endDate,
    required this.onPickStartDate,
    required this.onPickEndDate,
    required this.onDateRangeChanged,
    this.selectedVehicle,
    required this.countByVehicle,
    required this.allVehicles,
    required this.onVehicleSelected,
  });

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd/MM/yyyy');

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Row 1: Search Box + Status Filter Chips ──────────────
          Row(
            children: [
              // Search Field
              Expanded(
                flex: 4,
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'ค้นหาลูกค้า, เบอร์โทร, เลขบิล #, คนขับ, รถ...',
                      hintStyle: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                      prefixIcon: const Icon(Icons.search, size: 20, color: Colors.indigo),
                      suffixIcon: searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: onClearSearch,
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Colors.indigo, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Status Filter Chips
              Expanded(
                flex: 6,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _statusFilterChip(
                        label: 'ทั้งหมด ($totalCount)',
                        filterValue: 'ALL',
                        activeColor: Colors.indigo,
                      ),
                      const SizedBox(width: 6),
                      _statusFilterChip(
                        label: '⏳ รอส่ง ($pendingCount)',
                        filterValue: 'PENDING',
                        activeColor: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 6),
                      _statusFilterChip(
                        label: '🚚 กำลังส่ง ($shippingCount)',
                        filterValue: 'SHIPPING',
                        activeColor: Colors.blue.shade700,
                      ),
                      const SizedBox(width: 6),
                      _statusFilterChip(
                        label: '✅ เสร็จสิ้น ($completedCount)',
                        filterValue: 'COMPLETED',
                        activeColor: Colors.green.shade700,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),
          const Divider(height: 1),
          const SizedBox(height: 6),

          // ── Row 2: Date Filters & Vehicle Chips ──────────────────
          Row(
            children: [
              // Date Range Picker Section
              QuickDateRangeSelector(
                currentRange: DateTimeRange(start: startDate, end: endDate),
                onChanged: onDateRangeChanged,
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: onPickStartDate,
                    icon: const Icon(Icons.calendar_today, size: 14),
                    label: Text(
                      dateFormat.format(startDate),
                      style: const TextStyle(fontSize: 13),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('-', style: TextStyle(color: Colors.grey)),
                  ),
                  OutlinedButton.icon(
                    onPressed: onPickEndDate,
                    icon: const Icon(Icons.calendar_today, size: 14),
                    label: Text(
                      dateFormat.format(endDate),
                      style: const TextStyle(fontSize: 13),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              const VerticalDivider(width: 1),
              const SizedBox(width: 8),

              // Vehicle Filter Section
              const Icon(Icons.directions_car, size: 18, color: Colors.indigo),
              const SizedBox(width: 6),
              const Text('รถ: ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(width: 4),

              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: const Text('ทั้งหมด', style: TextStyle(fontSize: 12)),
                          selected: selectedVehicle == null,
                          onSelected: (_) => onVehicleSelected(null),
                          selectedColor: Colors.indigo.shade100,
                          checkmarkColor: Colors.indigo,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      ...countByVehicle.entries.map((e) {
                        final plate = e.key;
                        final count = e.value;

                        String displayName = plate;
                        if (plate != 'ไม่ระบุ') {
                          final matched = allVehicles
                              .where((v) =>
                                  (v['vehicle_plate']
                                          ?.toString()
                                          .trim()
                                          .toUpperCase() ??
                                      '') ==
                                  plate)
                              .toList();
                          if (matched.isNotEmpty) {
                            final type = matched.first['vehicle_type']
                                    ?.toString()
                                    .trim() ??
                                '';
                            if (type.isNotEmpty) {
                              displayName = '$type $plate';
                            }
                          }
                        }

                        final isSelected = selectedVehicle == plate;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            label: Text('$displayName ($count)', style: const TextStyle(fontSize: 12)),
                            selected: isSelected,
                            onSelected: (v) => onVehicleSelected(v ? plate : null),
                            selectedColor: Colors.indigo.shade100,
                            checkmarkColor: Colors.indigo,
                            visualDensity: VisualDensity.compact,
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusFilterChip({
    required String label,
    required String filterValue,
    required Color activeColor,
  }) {
    final isSelected = selectedStatusFilter == filterValue;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? Colors.white : Colors.grey.shade800,
        ),
      ),
      selected: isSelected,
      selectedColor: activeColor,
      backgroundColor: Colors.grey.shade100,
      showCheckmark: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected ? activeColor : Colors.grey.shade300,
        ),
      ),
      onSelected: (_) => onStatusFilterChanged(filterValue),
    );
  }
}
