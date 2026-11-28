import 'package:flutter/material.dart';
import '../../../../models/hr/special_holiday.dart';

/// Banner widget for special holidays displayed in the Attendance tab.
/// Extracted from _HrAttendanceTabState._buildSpecialHolidayBanner.
class SpecialHolidayBanner extends StatelessWidget {
  final List<SpecialHoliday> holidays;

  const SpecialHolidayBanner({super.key, required this.holidays});

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayHoliday = holidays.where((h) {
      final d = h.date;
      return d.year == today.year && d.month == today.month && d.day == today.day;
    }).firstOrNull;

    if (todayHoliday == null) return const SizedBox.shrink();

    final isHalf = todayHoliday.isHalfDay;
    final accentColor = isHalf ? Colors.orange.shade800 : Colors.teal;
    final bannerText = isHalf
        ? '🌗 วันหยุดพิเศษ (${todayHoliday.typeLabel}): ${todayHoliday.name} — ครึ่งวันที่ร้านเปิดคิดเวลาทำงาน / ขาด / ลาตามจริง (0.5 วัน)'
        : '🏖️ วันหยุดพิเศษ: ${todayHoliday.name} — พนักงานรายเดือนไม่นับขาดงานวันนี้';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(isHalf ? Icons.timelapse : Icons.beach_access, color: accentColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              bannerText,
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
