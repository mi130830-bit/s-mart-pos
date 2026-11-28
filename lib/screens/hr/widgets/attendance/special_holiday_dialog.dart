import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/special_holiday.dart';
import '../../../../state/hr/attendance_provider.dart';
import '../../../../services/alert_service.dart';


class SpecialHolidayDialog extends ConsumerStatefulWidget {
  const SpecialHolidayDialog({super.key});

  @override
  ConsumerState<SpecialHolidayDialog> createState() => _SpecialHolidayDialogState();
}

class _SpecialHolidayDialogState extends ConsumerState<SpecialHolidayDialog> {
  final _nameController = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  String _selectedType = SpecialHoliday.fullDay;

  static const _typeOptions = <({String value, String label, String hint})>[
    (
      value: SpecialHoliday.fullDay,
      label: 'เต็มวัน',
      hint: 'ปิดร้านทั้งวัน',
    ),
    (
      value: SpecialHoliday.halfMorning,
      label: 'ปิดครึ่งเช้า',
      hint: 'เปิดบ่าย 12:00–17:00',
    ),
    (
      value: SpecialHoliday.halfAfternoon,
      label: 'ปิดครึ่งบ่าย',
      hint: 'เปิดเช้า 07:00–12:00',
    ),
  ];

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _addHoliday() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      AlertService.show(context: context, message: 'กรุณาระบุชื่อวันหยุด', type: 'error');
      return;
    }
    try {
      await ref.read(attendanceProvider.notifier).addSpecialHoliday(
            _selectedDate,
            name,
            holidayType: _selectedType,
          );
      if (mounted) {
        final typeLabel = _typeOptions
            .firstWhere((o) => o.value == _selectedType)
            .label;
        _nameController.clear();
        setState(() => _selectedType = SpecialHoliday.fullDay);
        AlertService.show(
          context: context,
          message: 'เพิ่มวันหยุดพิเศษ "$name" ($typeLabel - ${DateFormat('d MMM yyyy').format(_selectedDate)}) เรียบร้อย 🟢',
          type: 'success',
        );
      }
    } catch (e) {
      if (mounted) AlertService.show(context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
    }
  }

  Future<void> _removeHoliday(DateTime date, String name) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบวันหยุด'),
        content: Text('ต้องการลบวันหยุดพิเศษ "$name" ออกจากระบบใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      try {
        await ref.read(attendanceProvider.notifier).removeSpecialHoliday(date);
        if (mounted) AlertService.show(context: context, message: 'ลบวันหยุดพิเศษเรียบร้อย', type: 'success');
      } catch (e) {
        if (mounted) AlertService.show(context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final holidays = ref.watch(attendanceProvider).specialHolidays;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.beach_access, color: Colors.teal),
          SizedBox(width: 8),
          Text('จัดการวันหยุดพิเศษ', style: TextStyle(color: Colors.teal)),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('เพิ่มวันหยุดพิเศษ', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text(DateFormat('d MMM yyyy').format(_selectedDate)),
                  onPressed: _pickDate,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อวันหยุด',
                      border: OutlineInputBorder(),
                      isDense: true,
                      hintText: 'เช่น ปิดร้านกะทันหัน',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('เพิ่ม'),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                  onPressed: _addHoliday,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _typeOptions.map((opt) {
                final selected = _selectedType == opt.value;
                final isHalf = opt.value != SpecialHoliday.fullDay;
                final activeColor = isHalf ? Colors.orange.shade700 : Colors.teal;
                return ChoiceChip(
                  label: Text('${opt.label} (${opt.hint})'),
                  selected: selected,
                  selectedColor: activeColor.withValues(alpha: 0.18),
                  checkmarkColor: activeColor,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    color: selected ? activeColor : Colors.black87,
                  ),
                  side: BorderSide(
                    color: selected ? activeColor : Colors.grey.shade400,
                  ),
                  onSelected: (_) => setState(() => _selectedType = opt.value),
                );
              }).toList(),
            ),
            const Divider(height: 24),
            const Text('รายการวันหยุดพิเศษ', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (holidays.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('ยังไม่มีวันหยุดพิเศษในระบบ', style: TextStyle(color: Colors.grey)),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 250),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: holidays.length,
                  itemBuilder: (context, index) {
                    final h = holidays[index];
                    final isHalf = h.isHalfDay;
                    final badgeColor = isHalf ? Colors.orange.shade700 : Colors.teal;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isHalf ? Icons.timelapse : Icons.beach_access,
                        color: badgeColor,
                        size: 20,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              h.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              h.typeLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: badgeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(DateFormat('EEEE d MMMM yyyy', 'th').format(h.date)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                        tooltip: 'ลบวันหยุดนี้',
                        onPressed: () => _removeHoliday(h.date, h.name),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
      ],
    );
  }
}
