import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/attendance_log.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../models/hr/leave_request.dart';
import '../../../../models/hr/special_holiday.dart';
import '../../../../repositories/hr/attendance_repository.dart';
import '../../../../repositories/hr/special_holiday_repository.dart';
import '../../../../services/hr/attendance_calculation_service.dart';
import '../../../../state/auth_provider.dart';
import '../../../../utils/snackbar_utils.dart';

class RetroactiveAttendanceDialog extends ConsumerStatefulWidget {
  final EmployeeProfile employee;
  final DateTime targetDate;
  final AttendanceLog? existingLog;
  final LeaveRequest? existingLeave;
  final String? initialPreset; // 'HALF_MORNING_WORK', 'HALF_AFTERNOON_WORK', 'FULL_DAY_WORK'

  const RetroactiveAttendanceDialog({
    super.key,
    required this.employee,
    required this.targetDate,
    this.existingLog,
    this.existingLeave,
    this.initialPreset,
  });

  static Future<bool> show(
    BuildContext context, {
    required EmployeeProfile employee,
    required DateTime targetDate,
    AttendanceLog? existingLog,
    LeaveRequest? existingLeave,
    String? initialPreset,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => RetroactiveAttendanceDialog(
        employee: employee,
        targetDate: targetDate,
        existingLog: existingLog,
        existingLeave: existingLeave,
        initialPreset: initialPreset,
      ),
    );
    return result == true;
  }

  @override
  ConsumerState<RetroactiveAttendanceDialog> createState() =>
      _RetroactiveAttendanceDialogState();
}

class _RetroactiveAttendanceDialogState
    extends ConsumerState<RetroactiveAttendanceDialog> {
  late TextEditingController _inHourCtrl;
  late TextEditingController _inMinCtrl;
  late TextEditingController _outHourCtrl;
  late TextEditingController _outMinCtrl;
  late TextEditingController _reasonCtrl;

  String? _leaveAdjustment; // null, 'HALF_AFTERNOON', 'HALF_MORNING', 'CANCEL_LEAVE'
  bool _hasClockOut = true;
  bool _saving = false;
  SpecialHoliday? _specialHoliday;

  @override
  void initState() {
    super.initState();
    final shift = AttendanceCalculationService.getShiftStart(
      widget.employee.roleType,
    );
    final existingIn = widget.existingLog?.clockIn;
    final existingOut = widget.existingLog?.clockOut;

    int inH = existingIn?.hour ?? shift.hour;
    int inM = existingIn?.minute ?? shift.minute;
    int outH = existingOut?.hour ?? 17;
    int outM = existingOut?.minute ?? 0;

    final now = DateTime.now();
    final isToday = widget.targetDate.year == now.year &&
        widget.targetDate.month == now.month &&
        widget.targetDate.day == now.day;

    _hasClockOut = existingOut != null || !isToday || widget.initialPreset != null;

    var defaultReason = widget.existingLog?.overrideReason ?? '';

    if (widget.initialPreset == 'HALF_MORNING_WORK') {
      inH = shift.hour;
      inM = shift.minute;
      outH = 12;
      outM = 0;
      _hasClockOut = true;
      _leaveAdjustment = widget.existingLeave != null ? 'HALF_AFTERNOON' : null;
      if (defaultReason.isEmpty) {
        defaultReason = 'ปรับเวลาเข้างาน: มาครึ่งวันเช้า (ลาครึ่งวันบ่าย 0.5 วัน)';
      }
    } else if (widget.initialPreset == 'HALF_AFTERNOON_WORK') {
      inH = 12;
      inM = 0;
      outH = 17;
      outM = 0;
      _hasClockOut = true;
      _leaveAdjustment = widget.existingLeave != null ? 'HALF_MORNING' : null;
      if (defaultReason.isEmpty) {
        defaultReason = 'ปรับเวลาเข้างาน: มาครึ่งวันบ่าย (ลาครึ่งวันเช้า 0.5 วัน)';
      }
    } else if (widget.initialPreset == 'FULL_DAY_WORK') {
      inH = shift.hour;
      inM = shift.minute;
      outH = 17;
      outM = 0;
      _hasClockOut = true;
      _leaveAdjustment = widget.existingLeave != null ? 'CANCEL_LEAVE' : null;
      if (defaultReason.isEmpty) {
        defaultReason = 'ปรับเวลาเข้างาน: มาทำงานเต็มวัน (ยกเลิกใบลา)';
      }
    } else if (defaultReason.isEmpty) {
      defaultReason = 'แก้ไขเวลาเข้า-ออกงานย้อนหลัง';
    }

    _inHourCtrl = TextEditingController(text: inH.toString().padLeft(2, '0'));
    _inMinCtrl = TextEditingController(text: inM.toString().padLeft(2, '0'));
    _outHourCtrl = TextEditingController(text: outH.toString().padLeft(2, '0'));
    _outMinCtrl = TextEditingController(text: outM.toString().padLeft(2, '0'));
    _reasonCtrl = TextEditingController(text: defaultReason);
    _loadSpecialHoliday();
  }

  Future<void> _loadSpecialHoliday() async {
    try {
      final d = DateTime(
        widget.targetDate.year,
        widget.targetDate.month,
        widget.targetDate.day,
      );
      final map = await SpecialHolidayRepository().getHolidayMapInRange(d, d);
      final key =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      if (mounted && map[key] != null) {
        setState(() => _specialHoliday = map[key]);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _inHourCtrl.dispose();
    _inMinCtrl.dispose();
    _outHourCtrl.dispose();
    _outMinCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(String preset) {
    final shift = AttendanceCalculationService.getShiftStart(
      widget.employee.roleType,
    );
    setState(() {
      if (preset == 'HALF_MORNING_WORK') {
        _inHourCtrl.text = shift.hour.toString().padLeft(2, '0');
        _inMinCtrl.text = shift.minute.toString().padLeft(2, '0');
        _outHourCtrl.text = '12';
        _outMinCtrl.text = '00';
        _hasClockOut = true;
        _leaveAdjustment = widget.existingLeave != null ? 'HALF_AFTERNOON' : null;
        _reasonCtrl.text = 'ปรับเวลาเข้างาน: มาครึ่งวันเช้า (ลาครึ่งบ่าย 0.5 วัน)';
      } else if (preset == 'HALF_AFTERNOON_WORK') {
        _inHourCtrl.text = '12';
        _inMinCtrl.text = '00';
        _outHourCtrl.text = '17';
        _outMinCtrl.text = '00';
        _hasClockOut = true;
        _leaveAdjustment = widget.existingLeave != null ? 'HALF_MORNING' : null;
        _reasonCtrl.text = 'ปรับเวลาเข้างาน: มาครึ่งวันบ่าย (ลาครึ่งเช้า 0.5 วัน)';
      } else if (preset == 'FULL_DAY_WORK') {
        _inHourCtrl.text = shift.hour.toString().padLeft(2, '0');
        _inMinCtrl.text = shift.minute.toString().padLeft(2, '0');
        _outHourCtrl.text = '17';
        _outMinCtrl.text = '00';
        _hasClockOut = true;
        _leaveAdjustment = widget.existingLeave != null ? 'CANCEL_LEAVE' : null;
        _reasonCtrl.text = 'ปรับเวลาเข้างาน: มาทำงานเต็มวัน';
      }
    });
  }

  double _previewWorkDays() {
    final inH = (int.tryParse(_inHourCtrl.text) ?? 7).clamp(0, 23);
    final inM = (int.tryParse(_inMinCtrl.text) ?? 0).clamp(0, 59);
    final clockIn = DateTime(
      widget.targetDate.year,
      widget.targetDate.month,
      widget.targetDate.day,
      inH,
      inM,
    );
    DateTime? clockOut;
    if (_hasClockOut) {
      final outH = (int.tryParse(_outHourCtrl.text) ?? 17).clamp(0, 23);
      final outM = (int.tryParse(_outMinCtrl.text) ?? 0).clamp(0, 59);
      clockOut = DateTime(
        widget.targetDate.year,
        widget.targetDate.month,
        widget.targetDate.day,
        outH,
        outM,
      );
      if (clockOut.isBefore(clockIn)) return 0.0;
    }
    final tempLog = AttendanceLog(
      id: widget.existingLog?.id ?? 0,
      employeeId: widget.employee.id,
      date: widget.targetDate,
      clockIn: clockIn,
      clockOut: clockOut,
      tempOut: widget.existingLog?.tempOut,
      backToWork: widget.existingLog?.backToWork,
      tempOut2: widget.existingLog?.tempOut2,
      backToWork2: widget.existingLog?.backToWork2,
      tempOut3: widget.existingLog?.tempOut3,
      backToWork3: widget.existingLog?.backToWork3,
      method: 'HR_OVERRIDE',
      status: 'ON_TIME',
    );
    return AttendanceCalculationService.computeWorkDaysForLog(
      tempLog,
      isFinalDay: false,
      roleType: widget.employee.roleType,
      specialHoliday: _specialHoliday,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    final inH = int.tryParse(_inHourCtrl.text.trim());
    final inM = int.tryParse(_inMinCtrl.text.trim());
    if (inH == null || inM == null || inH < 0 || inH > 23 || inM < 0 || inM > 59) {
      SnackbarUtils.showLeft(context, 'กรุณากรอกเวลาเข้างานให้ถูกต้อง (00:00 - 23:59)', isError: true);
      return;
    }
    final clockIn = DateTime(
      widget.targetDate.year,
      widget.targetDate.month,
      widget.targetDate.day,
      inH,
      inM,
    );

    DateTime? clockOut;
    if (_hasClockOut) {
      final outH = int.tryParse(_outHourCtrl.text.trim());
      final outM = int.tryParse(_outMinCtrl.text.trim());
      if (outH == null || outM == null || outH < 0 || outH > 23 || outM < 0 || outM > 59) {
        SnackbarUtils.showLeft(context, 'กรุณากรอกเวลาออกงานให้ถูกต้อง (00:00 - 23:59)', isError: true);
        return;
      }
      clockOut = DateTime(
        widget.targetDate.year,
        widget.targetDate.month,
        widget.targetDate.day,
        outH,
        outM,
      );
      if (clockOut.isBefore(clockIn)) {
        SnackbarUtils.showLeft(context, 'เวลาออกงานต้องไม่ก่อนเวลาเข้างาน', isError: true);
        return;
      }
    }

    final reason = _reasonCtrl.text.trim();
    if (reason.isEmpty) {
      SnackbarUtils.showLeft(context, 'กรุณาระบุเหตุผลการแก้ไขเวลาทำงาน', isError: true);
      return;
    }

    setState(() => _saving = true);
    try {
      final overrideBy = ref.read(authProvider).currentUser?.id;
      await AttendanceRepository().saveRetroactiveAttendanceAndLeave(
        employeeId: widget.employee.id,
        targetDate: widget.targetDate,
        clockIn: clockIn,
        clockOut: clockOut,
        roleType: widget.employee.roleType,
        overrideBy: overrideBy,
        overrideReason: reason,
        leaveToAdjust: widget.existingLeave,
        leaveAdjustment: _leaveAdjustment,
      );
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        SnackbarUtils.showLeft(context, 'บันทึกไม่สำเร็จ: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewDays = _previewWorkDays();
    final dateLabel = DateFormat('d MMM yyyy', 'th').format(widget.targetDate);
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.edit_calendar, color: Colors.indigo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'แก้ไขเวลาทำงาน / วันลา ($dateLabel)',
              style: const TextStyle(fontSize: 17),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'พนักงาน: ${widget.employee.displayName ?? widget.employee.id}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.green.shade300),
                    ),
                    child: Text(
                      'นับวันทำงาน: ${previewDays.toStringAsFixed(1)} วัน',
                      style: TextStyle(
                        color: Colors.green.shade800,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('ตั้งค่าด่วน (คลิกเดียวจบ):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.wb_twilight,
                        size: 16, color: Colors.orange),
                    label: const Text('มาครึ่งเช้า (ลาบ่าย 0.5)',
                        style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyPreset('HALF_MORNING_WORK'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.wb_sunny,
                        size: 16, color: Colors.amber),
                    label: const Text('มาครึ่งบ่าย (ลาเช้า 0.5)',
                        style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyPreset('HALF_AFTERNOON_WORK'),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.check_circle,
                        size: 16, color: Colors.green),
                    label: Text(
                      widget.existingLeave != null
                          ? 'มาเต็มวัน (ยกเลิกใบลา)'
                          : 'มาเต็มวัน',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => _applyPreset('FULL_DAY_WORK'),
                  ),
                ],
              ),
              if (widget.existingLeave != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'พบใบลาที่อนุมัติแล้วในวันนี้ (${widget.existingLeave!.leaveFormat} • ${widget.existingLeave!.totalDays} วัน)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Colors.orange.shade900,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String?>(
                        initialValue: _leaveAdjustment,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'การจัดการใบลาในวันนี้',
                          border: OutlineInputBorder(),
                          filled: true,
                          fillColor: Colors.white,
                        ),
                        items: const [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text('คงสถานะใบลาเดิมไว้ (ไม่เปลี่ยนใบลา)'),
                          ),
                          DropdownMenuItem<String?>(
                            value: 'HALF_AFTERNOON',
                            child: Text('ปรับเป็นลาครึ่งวันบ่าย (0.5 วัน)'),
                          ),
                          DropdownMenuItem<String?>(
                            value: 'HALF_MORNING',
                            child: Text('ปรับเป็นลาครึ่งวันเช้า (0.5 วัน)'),
                          ),
                          DropdownMenuItem<String?>(
                            value: 'CANCEL_LEAVE',
                            child: Text('ยกเลิกใบลาวันนี้ (คืนสิทธิ์วันลา)'),
                          ),
                        ],
                        onChanged: (val) =>
                            setState(() => _leaveAdjustment = val),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _TimePairBox(
                      label: 'เวลาเข้างาน',
                      hourCtrl: _inHourCtrl,
                      minCtrl: _inMinCtrl,
                      onChanged: () => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Opacity(
                      opacity: _hasClockOut ? 1.0 : 0.45,
                      child: AbsorbPointer(
                        absorbing: !_hasClockOut,
                        child: _TimePairBox(
                          label: 'เวลาออกงาน',
                          hourCtrl: _outHourCtrl,
                          minCtrl: _outMinCtrl,
                          onChanged: () => setState(() {}),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('บันทึกเวลาออกงานด้วย'),
                value: _hasClockOut,
                onChanged: (val) => setState(() => _hasClockOut = val ?? true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'เหตุผล / หมายเหตุการแก้ไข *',
                  border: OutlineInputBorder(),
                  isDense: true,
                  prefixIcon: Icon(Icons.note_alt_outlined),
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save),
          label: Text(_saving ? 'กำลังบันทึก...' : 'บันทึกการแก้ไข'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _TimePairBox extends StatelessWidget {
  final String label;
  final TextEditingController hourCtrl;
  final TextEditingController minCtrl;
  final VoidCallback onChanged;

  const _TimePairBox({
    required this.label,
    required this.hourCtrl,
    required this.minCtrl,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: hourCtrl,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text(':',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            ),
            Expanded(
              child: TextField(
                controller: minCtrl,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                  isDense: true,
                ),
                onChanged: (_) => onChanged(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
