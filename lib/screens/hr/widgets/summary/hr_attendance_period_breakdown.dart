import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../models/hr/special_holiday.dart';
import '../../../../repositories/hr/attendance_repository.dart';
import '../../../../repositories/hr/employee_repository.dart';
import '../../../../repositories/hr/special_holiday_repository.dart';
import '../../../../services/hr/attendance_calculation_service.dart';
import '../../../../services/hr/attendance_report_service.dart';
import '../../../../state/hr/attendance_provider.dart';
import '../../../../state/hr/dashboard_attendance_provider.dart';
import '../../../../state/hr/leave_provider.dart';
import '../attendance/retroactive_attendance_dialog.dart';

class _EmployeePeriodRowData {
  final EmployeeProfile employee;
  final double presentDays;
  final double leaveDays;
  final double absentDays;
  final List<({AttendanceReportDay day, double workDays, bool isIncomplete})>
      workedEntries;
  final List<AttendanceReportDay> leaveEntries;
  final List<AttendanceReportDay> absentEntries;

  const _EmployeePeriodRowData({
    required this.employee,
    required this.presentDays,
    required this.leaveDays,
    required this.absentDays,
    required this.workedEntries,
    required this.leaveEntries,
    required this.absentEntries,
  });

  bool get hasAnyIssue =>
      absentDays > 0 ||
      leaveDays > 0 ||
      workedEntries.any((e) {
        final expectedWork =
            AttendanceCalculationService.isRegularHalfDaySaturday(e.day.date) ||
                    (e.day.holiday != null && !e.day.isFullDayHoliday)
                ? 0.5
                : 1.0;
        return e.workDays < expectedWork || e.isIncomplete;
      });
}

class HrAttendancePeriodBreakdown extends ConsumerStatefulWidget {
  final int? selectedEmployeeId;
  final int refreshNonce;
  final VoidCallback? onDataChanged;

  const HrAttendancePeriodBreakdown({
    super.key,
    this.selectedEmployeeId,
    this.refreshNonce = 0,
    this.onDataChanged,
  });

  @override
  ConsumerState<HrAttendancePeriodBreakdown> createState() =>
      _HrAttendancePeriodBreakdownState();
}

class _HrAttendancePeriodBreakdownState
    extends ConsumerState<HrAttendancePeriodBreakdown> {
  String _mode = 'WEEK'; // 'WEEK' or 'MONTH'
  late DateTime _anchorDate;
  String _filter = 'ALL'; // 'ALL', 'ABSENT_LEAVE', 'PARTIAL'
  bool _loading = true;
  String? _error;
  List<_EmployeePeriodRowData> _rows = [];
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _anchorDate = DateTime.now();
    _load();
  }

  @override
  void didUpdateWidget(covariant HrAttendancePeriodBreakdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedEmployeeId != oldWidget.selectedEmployeeId ||
        widget.refreshNonce != oldWidget.refreshNonce) {
      _load();
    }
  }

  ({DateTime start, DateTime end}) _periodRange() {
    final normalized =
        DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day);
    if (_mode == 'WEEK') {
      // สัปดาห์ทำงานร้าน: จันทร์ – เสาร์
      final monday =
          normalized.subtract(Duration(days: normalized.weekday - 1));
      final saturday = DateTime(monday.year, monday.month, monday.day + 5);
      return (start: monday, end: saturday);
    }
    final monthStart = DateTime(normalized.year, normalized.month, 1);
    final monthEnd = DateTime(normalized.year, normalized.month + 1, 0);
    return (start: monthStart, end: monthEnd);
  }

  Future<void> _load() async {
    final reqId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final range = _periodRange();
      final now = DateTime.now();
      final allEmployees = await EmployeeRepository().getAll(activeOnly: true);
      final employees = widget.selectedEmployeeId == null
          ? allEmployees
          : allEmployees
              .where((e) => e.id == widget.selectedEmployeeId)
              .toList();

      final leaveMapByEmp =
          await AttendanceRepository().getApprovedLeaveDaysByDateRange(
        range.start,
        range.end,
      );
      Map<String, SpecialHoliday> holidaysByDate = {};
      try {
        holidaysByDate = await SpecialHolidayRepository()
            .getHolidayMapInRange(range.start, range.end);
      } catch (_) {}

      final reportSvc = AttendanceReportService();
      final List<_EmployeePeriodRowData> nextRows = [];

      for (final emp in employees) {
        if (!mounted || reqId != _requestId) return;
        final days = await reportSvc.load(
          emp,
          range.start,
          range.end,
          now: now,
        );
        final empLeaveMap = leaveMapByEmp[emp.id] ?? const <String, double>{};

        double totalWork = 0.0;
        double totalLeave = 0.0;
        double totalAbsent = 0.0;
        final workedEntries = <({
          AttendanceReportDay day,
          double workDays,
          bool isIncomplete,
        })>[];
        final leaveEntries = <AttendanceReportDay>[];
        final absentEntries = <AttendanceReportDay>[];

        for (final day in days) {
          final dateKey =
              '${day.date.year.toString().padLeft(4, '0')}-${day.date.month.toString().padLeft(2, '0')}-${day.date.day.toString().padLeft(2, '0')}';

          if (day.present && day.log != null) {
            final isFinal = day.date.year == range.end.year &&
                day.date.month == range.end.month &&
                day.date.day == range.end.day;
            final workDays = AttendanceCalculationService.computeWorkDaysForLog(
              day.log!,
              isFinalDay: isFinal,
              roleType: emp.roleType,
              specialHoliday: holidaysByDate[dateKey],
              approvedLeaveDays: empLeaveMap[dateKey] ?? day.leaveDays,
            );
            totalWork += workDays;
            final incomplete = day.log!.clockOut == null && !day.today;
            workedEntries.add((
              day: day,
              workDays: workDays,
              isIncomplete: incomplete,
            ));
          }

          if (day.hasLeave) {
            totalLeave += day.leaveDays;
            leaveEntries.add(day);
          }

          if (day.absent > 0) {
            totalAbsent += day.absent;
            absentEntries.add(day);
          }
        }

        nextRows.add(_EmployeePeriodRowData(
          employee: emp,
          presentDays: totalWork,
          leaveDays: totalLeave,
          absentDays: totalAbsent,
          workedEntries: workedEntries,
          leaveEntries: leaveEntries,
          absentEntries: absentEntries,
        ));
      }

      if (mounted && reqId == _requestId) {
        setState(() {
          _rows = nextRows;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && reqId == _requestId) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _shiftPeriod(int delta) {
    setState(() {
      if (_mode == 'WEEK') {
        _anchorDate = _anchorDate.add(Duration(days: delta * 7));
      } else {
        _anchorDate =
            DateTime(_anchorDate.year, _anchorDate.month + delta, 1);
      }
    });
    _load();
  }

  Future<void> _editDay(EmployeeProfile emp, AttendanceReportDay day) async {
    final approvedLeave =
        day.leaves.where((l) => l.status == 'APPROVED').firstOrNull ??
            day.leaves.firstOrNull;
    final saved = await RetroactiveAttendanceDialog.show(
      context,
      employee: emp,
      targetDate: day.date,
      existingLog: day.log,
      existingLeave: approvedLeave,
    );
    if (saved && mounted) {
      await _load();
      ref.invalidate(dashboardAttendanceProvider);
      ref.read(attendanceProvider.notifier).loadToday();
      ref.read(leaveProvider.notifier).loadAllHistory();
      widget.onDataChanged?.call();
    }
  }

  String _formatPeriodTitle(({DateTime start, DateTime end}) range) {
    if (_mode == 'WEEK') {
      final sFmt = DateFormat('d MMM', 'th').format(range.start);
      final eFmt = DateFormat('d MMM', 'th').format(range.end);
      return '$sFmt – $eFmt ${range.end.year + 543}';
    }
    return '${DateFormat('MMMM', 'th').format(range.start)} ${range.start.year + 543}';
  }

  String _roleLabel(String roleType) => switch (roleType.toUpperCase()) {
        'ADMIN' => 'Admin',
        'HR' => 'HR',
        'DRIVER' => 'คนขับรถ',
        'GAS_STATION' => 'ปั๊มน้ำมัน',
        'CASHIER' || 'REQUESTER' => 'หน้าร้าน (Cashier)',
        _ => roleType,
      };

  @override
  Widget build(BuildContext context) {
    final range = _periodRange();
    final filteredRows = _rows.where((row) {
      if (_filter == 'ABSENT_LEAVE') {
        return row.absentDays > 0 || row.leaveDays > 0;
      }
      if (_filter == 'PARTIAL') {
        return row.hasAnyIssue;
      }
      return true;
    }).toList();

    return Card(
      elevation: 2,
      margin: const EdgeInsets.only(top: 16, bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                const Text(
                  '📊 สรุปการมาทำงาน / ขาด / ลา แบบละเอียด (คลิกวันที่เพื่อแก้ไขย้อนหลังได้)',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'WEEK', label: Text('รายสัปดาห์ (จ.-ส.)')),
                        ButtonSegment(value: 'MONTH', label: Text('รายเดือน')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (sel) {
                        setState(() => _mode = sel.first);
                        _load();
                      },
                    ),
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chevron_left),
                            visualDensity: VisualDensity.compact,
                            tooltip: 'งวดก่อนหน้า',
                            onPressed: () => _shiftPeriod(-1),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              _formatPeriodTitle(range),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.chevron_right),
                            visualDensity: VisualDensity.compact,
                            tooltip: 'งวดถัดไป',
                            onPressed: () => _shiftPeriod(1),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => _anchorDate = DateTime.now());
                        _load();
                      },
                      child: const Text('งวดปัจจุบัน'),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: 'รีเฟรชตารางสรุป',
                      onPressed: _load,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('ทั้งหมด (${_rows.length})'),
                  selected: _filter == 'ALL',
                  onSelected: (_) => setState(() => _filter = 'ALL'),
                ),
                ChoiceChip(
                  label: Text(
                    'เฉพาะมีวันขาด/ลา (${_rows.where((r) => r.absentDays > 0 || r.leaveDays > 0).length})',
                  ),
                  selected: _filter == 'ABSENT_LEAVE',
                  onSelected: (_) => setState(() => _filter = 'ABSENT_LEAVE'),
                ),
                ChoiceChip(
                  label: const Text('มีมาไม่เต็มวัน / ลืมสแกนออก / ขาด-ลา'),
                  selected: _filter == 'PARTIAL',
                  onSelected: (_) => setState(() => _filter = 'PARTIAL'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const LinearProgressIndicator()
            else if (_error != null)
              Text('โหลดข้อมูลไม่สำเร็จ: $_error',
                  style: const TextStyle(color: Colors.red))
            else if (filteredRows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text('ไม่มีรายการตามเงื่อนไขที่เลือก')),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filteredRows.length,
                separatorBuilder: (_, __) => const Divider(height: 16),
                itemBuilder: (context, index) {
                  final item = filteredRows[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  item.employee.displayName ??
                                      'พนักงาน #${item.employee.id}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade200,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    _roleLabel(item.employee.roleType),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _CountPill(
                            label:
                                'มา ${NumberFormat('#,##0.##').format(item.presentDays)} วัน',
                            bg: Colors.green.shade50,
                            border: Colors.green.shade300,
                            fg: Colors.green.shade800,
                          ),
                          const SizedBox(width: 6),
                          _CountPill(
                            label:
                                'ลา ${NumberFormat('#,##0.##').format(item.leaveDays)} วัน',
                            bg: item.leaveDays > 0
                                ? Colors.orange.shade50
                                : Colors.grey.shade100,
                            border: item.leaveDays > 0
                                ? Colors.orange.shade300
                                : Colors.grey.shade300,
                            fg: item.leaveDays > 0
                                ? Colors.orange.shade900
                                : Colors.grey.shade700,
                          ),
                          const SizedBox(width: 6),
                          _CountPill(
                            label:
                                'ขาด ${NumberFormat('#,##0.##').format(item.absentDays)} วัน',
                            bg: item.absentDays > 0
                                ? Colors.red.shade50
                                : Colors.grey.shade100,
                            border: item.absentDays > 0
                                ? Colors.red.shade300
                                : Colors.grey.shade300,
                            fg: item.absentDays > 0
                                ? Colors.red.shade900
                                : Colors.grey.shade700,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (item.absentEntries.isNotEmpty)
                        _DayChipGroup(
                          label: '🔴 ขาดงาน:',
                          children: item.absentEntries.map((d) {
                            final dayText = DateFormat('E d MMM', 'th').format(d.date);
                            return _DayActionChip(
                              text:
                                  '$dayText (ขาด ${NumberFormat('#,##0.##').format(d.absent)})',
                              bg: Colors.red.shade50,
                              border: Colors.red.shade300,
                              fg: Colors.red.shade900,
                              onTap: () => _editDay(item.employee, d),
                            );
                          }).toList(),
                        ),
                      if (item.leaveEntries.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _DayChipGroup(
                            label: '🟠 ลางาน:',
                            children: item.leaveEntries.map((d) {
                              final dayText = DateFormat('E d MMM', 'th').format(d.date);
                              final approved = d.leaves
                                  .where((l) => l.status == 'APPROVED')
                                  .map(attendanceLeaveLabel)
                                  .join(', ');
                              return _DayActionChip(
                                text: '$dayText ($approved)',
                                bg: Colors.orange.shade50,
                                border: Colors.orange.shade300,
                                fg: Colors.orange.shade900,
                                onTap: () => _editDay(item.employee, d),
                              );
                            }).toList(),
                          ),
                        ),
                      if (item.workedEntries.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _DayChipGroup(
                            label: '🟢 มาทำงาน:',
                            children: item.workedEntries.map((entry) {
                              final d = entry.day;
                              final dayText = DateFormat('E d', 'th').format(d.date);
                              final inStr = d.log?.clockIn != null
                                  ? DateFormat('HH:mm').format(d.log!.clockIn!)
                                  : '-';
                              final outStr = d.log?.clockOut != null
                                  ? DateFormat('HH:mm').format(d.log!.clockOut!)
                                  : (d.today ? 'อยู่ระหว่างงาน' : 'ไม่สแกนออก');
                              final isPartial = entry.workDays < 1.0;
                              final warn = entry.isIncomplete || isPartial;
                              return _DayActionChip(
                                text:
                                    '$dayText ($inStr–$outStr • ${NumberFormat('#,##0.##').format(entry.workDays)})',
                                bg: warn
                                    ? Colors.blue.shade50
                                    : Colors.green.shade50,
                                border: warn
                                    ? Colors.blue.shade300
                                    : Colors.green.shade300,
                                fg: warn
                                    ? Colors.blue.shade900
                                    : Colors.green.shade900,
                                onTap: () => _editDay(item.employee, d),
                              );
                            }).toList(),
                          ),
                        ),
                      if (item.absentEntries.isEmpty &&
                          item.leaveEntries.isEmpty &&
                          item.workedEntries.isEmpty)
                        const Text(
                          'ไม่มีประวัติเข้างานหรือวันลาในช่วงที่เลือก',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color border;
  final Color fg;

  const _CountPill({
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 12),
      ),
    );
  }
}

class _DayChipGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const _DayChipGroup({required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        ...children,
      ],
    );
  }
}

class _DayActionChip extends StatelessWidget {
  final String text;
  final Color bg;
  final Color border;
  final Color fg;
  final VoidCallback onTap;

  const _DayActionChip({
    required this.text,
    required this.bg,
    required this.border,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}
