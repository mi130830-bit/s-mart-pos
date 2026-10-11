import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../services/hr/attendance_report_service.dart';

class HrAttendanceOverviewCalendar extends StatelessWidget {
  final DateTime month;
  final Map<EmployeeProfile, List<AttendanceReportDay>> reports;
  final bool Function(AttendanceReportDay) matches;
  final void Function(EmployeeProfile, AttendanceReportDay) onDetail;

  const HrAttendanceOverviewCalendar({
    super.key,
    required this.month,
    required this.reports,
    required this.matches,
    required this.onDetail,
  });

  Color _personColor(EmployeeProfile employee) {
    const colors = [
      Colors.teal,
      Colors.indigo,
      Colors.pink,
      Colors.amber,
      Colors.cyan,
      Colors.deepPurple,
      Colors.green,
      Colors.orange
    ];
    return colors[employee.id % colors.length];
  }

  String _status(AttendanceReportDay day) => [
        if (day.absent > 0) 'ขาด',
        if (day.hasLeave) 'ลา',
        if (day.present) 'มา',
        if (day.absent == 0 && !day.hasLeave && !day.present) day.status,
      ].join(' / ');

  Widget _entry(EmployeeProfile person, AttendanceReportDay day) => Row(
        children: [
          Icon(Icons.circle, size: 8, color: _personColor(person)),
          const SizedBox(width: 4),
          Expanded(
              child: Text(person.displayName ?? '${person.id}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12))),
          const SizedBox(width: 4),
          Text(_status(day),
              style: TextStyle(
                  fontSize: 11,
                  color: day.absent > 0
                      ? Colors.red.shade700
                      : day.hasLeave
                          ? Colors.blue.shade700
                          : Colors.green.shade700)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final count = DateTime(month.year, month.month + 1, 0).day;
    final holidays = <int, String>{};
    final byDate =
        <int, List<({EmployeeProfile person, AttendanceReportDay day})>>{};
    for (final entry in reports.entries) {
      for (final day in entry.value) {
        if (day.holiday != null) holidays[day.date.day] = day.holiday!;
        if (matches(day) && (day.absent > 0 || day.hasLeave || day.present)) {
          byDate
              .putIfAbsent(day.date.day, () => [])
              .add((person: entry.key, day: day));
        }
      }
    }
    return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: constraints.maxWidth < 840 ? 840 : constraints.maxWidth,
                child: Column(children: [
                  Row(
                      children: ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.']
                          .map((d) => Expanded(child: Center(child: Text(d))))
                          .toList()),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 7,
                            mainAxisExtent: 160,
                            crossAxisSpacing: 4,
                            mainAxisSpacing: 4),
                    itemCount: ((month.weekday - 1 + count + 6) ~/ 7) * 7,
                    itemBuilder: (context, index) {
                      final number = index - month.weekday + 2;
                      if (number < 1 || number > count) {
                        return const SizedBox.shrink();
                      }
                      final date = DateTime(month.year, month.month, number);
                      final people = byDate[number] ?? [];
                      return Material(
                        color: date.weekday == DateTime.sunday
                            ? Colors.grey.shade100
                            : Colors.transparent,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                            side: BorderSide(color: Colors.grey.shade300)),
                        child: InkWell(
                          key: ValueKey('overview-day-$number'),
                          onTap: () => showDialog<void>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                    title: Text(
                                        DateFormat('dd/MM/yyyy').format(date)),
                                    content: SizedBox(
                                        width: 520,
                                        child: people.isEmpty
                                            ? const Text(
                                                'ไม่มีรายการตามตัวกรอง')
                                            : SingleChildScrollView(
                                                child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                    for (final entry in people)
                                                      ListTile(
                                                        leading: Icon(
                                                            Icons.circle,
                                                            size: 12,
                                                            color: _personColor(
                                                                entry.person)),
                                                        title: Text(entry.person
                                                                .displayName ??
                                                            '${entry.person.id}'),
                                                        subtitle: Text(
                                                            entry.day.status),
                                                        trailing: const Icon(
                                                            Icons
                                                                .chevron_right),
                                                        onTap: () {
                                                          Navigator.pop(
                                                              dialogContext);
                                                          onDetail(entry.person,
                                                              entry.day);
                                                        },
                                                      ),
                                                  ]))),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dialogContext),
                                          child: const Text('ปิด'))
                                    ],
                                  )),
                          child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('$number',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  for (final entry in people.take(4))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 5),
                                      child: Tooltip(
                                          message:
                                              '${entry.person.displayName}: ${entry.day.status}',
                                          child:
                                              _entry(entry.person, entry.day)),
                                    ),
                                  if (people.length > 4)
                                    Text('+${people.length - 4} คน',
                                        style: const TextStyle(fontSize: 11)),
                                  if (people.isEmpty &&
                                      holidays.containsKey(number))
                                    Text(holidays[number]!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 11, color: Colors.grey)),
                                ],
                              )),
                        ),
                      );
                    },
                  ),
                ]),
              ),
            ));
  }
}
