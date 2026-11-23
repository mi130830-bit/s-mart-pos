import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../repositories/hr/employee_repository.dart';
import '../../../../services/hr/attendance_report_service.dart';
import '../../../../services/hr/attendance_report_export.dart';
import '../attendance/retroactive_attendance_dialog.dart';
import 'hr_attendance_overview_calendar.dart';

class HrAttendanceCalendar extends StatefulWidget {
  final int? employeeId;
  final ValueChanged<int?>? onEmployeeChanged;
  final VoidCallback? onDataChanged;
  final Future<List<EmployeeProfile>> Function()? loadEmployees;
  final Future<List<AttendanceReportDay>> Function(
      EmployeeProfile, DateTime, DateTime)? loadReport;
  const HrAttendanceCalendar(
      {super.key,
      this.employeeId,
      this.onEmployeeChanged,
      this.onDataChanged,
      this.loadEmployees,
      this.loadReport});

  @override
  State<HrAttendanceCalendar> createState() => _HrAttendanceCalendarState();
}

class _HrAttendanceCalendarState extends State<HrAttendanceCalendar> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<EmployeeProfile> _employees = [];
  int? _selectedId;
  List<AttendanceReportDay>? _days;
  Map<EmployeeProfile, List<AttendanceReportDay>> _reports = {};
  String? _error;
  String _filter = 'ขาดและลา';
  bool _loading = true;
  bool _exporting = false;
  int _request = 0;

  EmployeeProfile? get _employee {
    for (final employee in _employees) {
      if (employee.id == _selectedId) return employee;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant HrAttendanceCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.employeeId != oldWidget.employeeId &&
        widget.employeeId != _selectedId) {
      _selectedId = widget.employeeId;
      _load();
    }
  }

  Future<void> _initialize() async {
    try {
      final employees = await (widget.loadEmployees?.call() ??
          EmployeeRepository().getAll(activeOnly: false));
      if (!mounted) return;
      setState(() {
        _employees = employees;
        _selectedId = widget.employeeId;
      });
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    final employee = _employee;
    final month = _month;
    final employees =
        employee == null ? List<EmployeeProfile>.of(_employees) : [employee];
    setState(() {
      _loading = true;
      _error = null;
      _days = null;
      _reports = {};
    });
    try {
      final reports = <EmployeeProfile, List<AttendanceReportDay>>{};
      for (final person in employees) {
        if (!mounted || request != _request) return;
        reports[person] =
            await (widget.loadReport ?? AttendanceReportService().load)(
                person, month, DateTime(month.year, month.month + 1, 0));
      }
      if (mounted && request == _request) {
        setState(() {
          _reports = reports;
          _days = reports.values.expand((days) => days).toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  void _changeMonth(int offset) {
    setState(() => _month = DateTime(_month.year, _month.month + offset));
    _load();
  }

  Future<void> _export(String mode) async {
    final employees = mode.endsWith('all')
        ? List<EmployeeProfile>.of(_employees)
        : <EmployeeProfile>[if (_employee != null) _employee!];
    if (employees.isEmpty) return;
    final annual = mode.startsWith('year');
    final start = annual ? DateTime(_month.year) : _month;
    final end = annual
        ? DateTime(_month.year, 12, 31)
        : DateTime(_month.year, _month.month + 1, 0);
    final now = DateTime.now();
    setState(() => _exporting = true);
    try {
      final reports = <EmployeeProfile, List<AttendanceReportDay>>{};
      for (final employee in employees) {
        reports[employee] = await AttendanceReportService()
            .load(employee, start, end, now: now);
      }
      final path = await AttendanceReportExport.save(reports, start, end, now);
      if (mounted && path != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('บันทึกแล้ว: $path')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('ส่งออกไม่สำเร็จ: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  bool _matches(AttendanceReportDay day) => switch (_filter) {
        'ขาดและลา' => day.absent > 0 || day.hasLeave,
        'ขาด' => day.absent > 0,
        'ลา' => day.hasLeave,
        'มาทำงาน' => day.present,
        _ => true,
      };

  void _detail(AttendanceReportDay day, [EmployeeProfile? person]) {
    final targetPerson = person ?? _employee;
    String time(DateTime? value) =>
        value == null ? '-' : DateFormat('HH:mm').format(value);
    final approvedLeave = day.leaves.where((l) => l.status == 'APPROVED').firstOrNull ??
        day.leaves.firstOrNull;

    Future<void> openEditor(BuildContext dialogCtx, [String? preset]) async {
      if (targetPerson == null) return;
      final saved = await RetroactiveAttendanceDialog.show(
        context,
        employee: targetPerson,
        targetDate: day.date,
        existingLog: day.log,
        existingLeave: approvedLeave,
        initialPreset: preset,
      );
      if (saved) {
        if (dialogCtx.mounted) Navigator.pop(dialogCtx);
        await _load();
        widget.onDataChanged?.call();
      }
    }

    showDialog<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
              title: Text(
                  '${targetPerson?.displayName ?? ''} ${DateFormat('dd/MM/yyyy').format(day.date)}'),
              content: SizedBox(
                  width: 480,
                  child: SingleChildScrollView(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(day.status),
                      Text(
                          'เข้า ${time(day.log?.clockIn)}   ออก ${time(day.log?.clockOut)}'),
                      Text('วิธีลงเวลา: ${day.log?.method ?? '-'}'),
                      Text('ขาด ${day.absent} วัน / ลา ${day.leaveDays} วัน'),
                      for (final leave in day.leaves)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                                '${attendanceLeaveLabel(leave)}\n${leave.status == 'APPROVED' ? 'อนุมัติแล้ว' : 'รออนุมัติ'}\n${leave.reason ?? ''}')),
                      if (day.log?.note != null) Text(day.log!.note!),
                      if (day.log?.overrideReason != null)
                        Text(day.log!.overrideReason!),
                    ],
                  ))),
              actions: [
                if (targetPerson != null && approvedLeave != null) ...[
                  TextButton.icon(
                    icon: const Icon(Icons.wb_twilight, color: Colors.orange, size: 18),
                    label: const Text('มาครึ่งเช้า (ลาบ่าย 0.5)'),
                    onPressed: () => openEditor(dialogCtx, 'HALF_MORNING_WORK'),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.wb_sunny, color: Colors.amber, size: 18),
                    label: const Text('มาครึ่งบ่าย (ลาเช้า 0.5)'),
                    onPressed: () => openEditor(dialogCtx, 'HALF_AFTERNOON_WORK'),
                  ),
                ],
                if (targetPerson != null)
                  ElevatedButton.icon(
                    icon: const Icon(Icons.edit_calendar, size: 18),
                    label: const Text('แก้ไขเวลาเข้า-ออก / วันลา'),
                    onPressed: () => openEditor(dialogCtx),
                  ),
                TextButton(
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('ปิด'))
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    final days = _days ?? [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(height: 32),
      const Text('ปฏิทินวันขาดและวันลา',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
                width: 240,
                child: DropdownButtonFormField<int>(
                  initialValue: _employee?.id ?? 0,
                  key: ValueKey(_selectedId),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'ดูเฉพาะบุคคล'),
                  items: [
                    const DropdownMenuItem(
                        value: 0, child: Text('ทุกคน (ภาพรวม)')),
                    ..._employees.map((e) => DropdownMenuItem(
                        value: e.id,
                        child: Text(
                            '${e.displayName ?? e.id}${e.isActive ? '' : ' (พ้นสภาพ)'}',
                            overflow: TextOverflow.ellipsis)))
                  ],
                  onChanged: (id) {
                    setState(() => _selectedId = id == 0 ? null : id);
                    widget.onEmployeeChanged?.call(_selectedId);
                    _load();
                  },
                )),
            IconButton(
                tooltip: 'เดือนก่อน',
                onPressed: () => _changeMonth(-1),
                icon: const Icon(Icons.chevron_left)),
            TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                      context: context,
                      initialDate: _month,
                      firstDate: DateTime(1900),
                      lastDate: DateTime(2200));
                  if (picked != null && mounted) {
                    setState(
                        () => _month = DateTime(picked.year, picked.month));
                    _load();
                  }
                },
                child: Text(DateFormat('MMMM yyyy', 'th').format(_month))),
            IconButton(
                tooltip: 'เดือนถัดไป',
                onPressed: () => _changeMonth(1),
                icon: const Icon(Icons.chevron_right)),
            IconButton(
                tooltip: 'รีเฟรชปฏิทิน',
                onPressed: _loading
                    ? null
                    : (_employees.isEmpty ? _initialize : _load),
                icon: const Icon(Icons.refresh)),
            if (_exporting)
              const SizedBox(
                  width: 24, height: 24, child: CircularProgressIndicator())
            else
              PopupMenuButton<String>(
                  enabled: !_loading && _error == null && _employees.isNotEmpty,
                  tooltip: 'ส่งออก Excel',
                  onSelected: _export,
                  itemBuilder: (_) => [
                        if (_employee != null)
                          const PopupMenuItem(
                              value: 'month_one',
                              child: Text('เดือนที่เลือก - คนที่เลือก')),
                        const PopupMenuItem(
                            value: 'month_all',
                            child: Text('เดือนที่เลือก - ทุกคน')),
                        if (_employee != null)
                          const PopupMenuItem(
                              value: 'year_one',
                              child: Text('ปีที่เลือก - คนที่เลือก')),
                        const PopupMenuItem(
                            value: 'year_all',
                            child: Text('ปีที่เลือก - ทุกคน')),
                      ],
                  child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.download),
                        SizedBox(width: 8),
                        Text('ส่งออก Excel')
                      ]))),
          ]),
      const SizedBox(height: 12),
      Wrap(
          spacing: 8,
          children: ['ขาดและลา', 'ทั้งหมด', 'ขาด', 'ลา', 'มาทำงาน']
              .map((label) => ChoiceChip(
                  label: Text(label),
                  selected: _filter == label,
                  onSelected: (_) => setState(() => _filter = label)))
              .toList()),
      const SizedBox(height: 12),
      if (_loading)
        const LinearProgressIndicator()
      else if (_error != null)
        Text('โหลดข้อมูลไม่สำเร็จ: $_error',
            style: const TextStyle(color: Colors.red))
      else if (_employees.isEmpty)
        const Text('ไม่มีข้อมูลพนักงาน')
      else ...[
        if (_employee != null &&
            !attendanceAbsenceExempt(_employee!) &&
            _employee!.hireDate == null)
          const Text('ไม่ระบุวันเริ่มงาน: โปรดตรวจสอบยอดขาดย้อนหลัง',
              style: TextStyle(color: Colors.deepOrange)),
        if (_employee == null &&
            _employees
                .any((e) => !attendanceAbsenceExempt(e) && e.hireDate == null))
          Text(
              '${_employees.where((e) => !attendanceAbsenceExempt(e) && e.hireDate == null).length} คนไม่ระบุวันเริ่มงาน: โปรดตรวจสอบยอดขาดย้อนหลัง',
              style: const TextStyle(color: Colors.deepOrange)),
        const SizedBox(height: 12),
        if (_employee == null)
          HrAttendanceOverviewCalendar(
            month: _month,
            reports: _reports,
            matches: _matches,
            onDetail: (employee, day) => _detail(day, employee),
          )
        else
          LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                        width: constraints.maxWidth < 700
                            ? 700
                            : constraints.maxWidth,
                        child: Column(children: [
                          Row(
                              children: [
                            'จ.',
                            'อ.',
                            'พ.',
                            'พฤ.',
                            'ศ.',
                            'ส.',
                            'อา.'
                          ]
                                  .map((d) =>
                                      Expanded(child: Center(child: Text(d))))
                                  .toList()),
                          const SizedBox(height: 8),
                          GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 7,
                                      mainAxisExtent: 100,
                                      crossAxisSpacing: 4,
                                      mainAxisSpacing: 4),
                              itemCount:
                                  ((_month.weekday - 1 + days.length + 6) ~/
                                          7) *
                                      7,
                              itemBuilder: (context, index) {
                                final number = index - (_month.weekday - 1);
                                if (number < 0 || number >= days.length) {
                                  return const SizedBox.shrink();
                                }
                                final day = days[number];
                                final highlight = _matches(day);
                                final color = day.absent > 0
                                    ? Colors.red
                                    : day.hasLeave
                                        ? Colors.blue
                                        : day.present
                                            ? Colors.green
                                            : Colors.grey;
                                return Material(
                                  color: highlight
                                      ? color.withValues(alpha: 0.08)
                                      : Colors.transparent,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                      side: BorderSide(
                                          color: Colors.grey.shade300)),
                                  child: InkWell(
                                      onTap: () => _detail(day),
                                      child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text('${day.date.day}',
                                                    style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: day.today
                                                            ? Colors.teal
                                                            : null)),
                                                if (highlight) ...[
                                                  if (day.absent > 0)
                                                    Text('ขาด ${day.absent}',
                                                        style: const TextStyle(
                                                            color: Colors.red,
                                                            fontSize: 12)),
                                                  if (day.hasLeave)
                                                    const Text('ลา',
                                                        style: TextStyle(
                                                            color: Colors.blue,
                                                            fontSize: 12)),
                                                  if (day.present)
                                                    const Text('มาทำงาน',
                                                        style: TextStyle(
                                                            color: Colors.green,
                                                            fontSize: 12)),
                                                  if (!day.present &&
                                                      !day.hasLeave &&
                                                      day.absent == 0)
                                                    Text(day.status,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                            fontSize: 11)),
                                                ],
                                              ]))),
                                );
                              }),
                        ])),
                  )),
      ],
      const SizedBox(height: 24),
    ]);
  }
}
