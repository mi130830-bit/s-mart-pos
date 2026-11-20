import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../models/hr/attendance_log.dart';
import '../../../repositories/hr/attendance_repository.dart';
import '../../../repositories/hr/employee_repository.dart';
import '../../../repositories/hr/special_holiday_repository.dart';
import '../../../services/alert_service.dart';
import '../../../services/hr/attendance_calculation_service.dart';
import '../../../services/mysql_service.dart';
import '../../../services/pdf/weekly_payroll_voucher_pdf.dart';
import 'accounting_pack_preview.dart';

/// ปัดเศษวันทำงาน: หากมีเศษ >= 0.9 (เช่น 0.9, 4.9) ให้ปัดขึ้นเป็นจำนวนเต็ม 1.0 ตามกติการ้าน
double roundPayrollWorkDays(double value) {
  if (value <= 0) return 0.0;
  final floorVal = value.floorToDouble();
  final fraction = value - floorVal;
  if (fraction >= 0.899) {
    return floorVal + 1.0;
  }
  return double.parse(value.toStringAsFixed(2));
}

/// คำนวณจำนวนวันทำงานจากรายการลงเวลาในช่วงงวด (จันทร์ - เสาร์)
/// โดยปัดเศษรายวันหากได้ >= 0.9 เป็น 1.0 วัน และปัดเศษผลรวมอีกครั้งหากมีเศษ >= 0.9
double calculateVoucherWorkDaysForLogs(
  List<AttendanceLog> logs, {
  required DateTime periodEnd,
  required String roleType,
  Set<String> holidayDates = const {},
  Map<String, double> approvedLeaveDaysByDate = const {},
}) {
  double totalDays = 0.0;
  final seenDates = <String>{};
  for (final log in logs) {
    if (log.clockIn == null || log.status == 'ABSENT') continue;
    final dateKey =
        '${log.date.year.toString().padLeft(4, '0')}-${log.date.month.toString().padLeft(2, '0')}-${log.date.day.toString().padLeft(2, '0')}';
    if (holidayDates.contains(dateKey)) continue;
    if (!seenDates.add(dateKey)) continue;

    final isFinalDay = log.date.year == periodEnd.year &&
        log.date.month == periodEnd.month &&
        log.date.day == periodEnd.day;
    final rawDay = AttendanceCalculationService.calculateFractionalDays(
      log,
      isFinalDay: isFinalDay,
      roleType: roleType,
    );
    final cappedDay = AttendanceCalculationService.applyApprovedLeaveCap(
      rawDay,
      hasClockOut: log.clockOut != null,
      approvedLeaveDays: approvedLeaveDaysByDate[dateKey] ?? 0.0,
    );
    totalDays += roundPayrollWorkDays(cappedDay);
  }
  return roundPayrollWorkDays(totalDays);
}

String formatPayrollWorkDays(double days) {
  return NumberFormat('#,##0.##').format(days);
}

String _isoDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// แสดง Dialog ร่างและปรับแก้ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)
/// พร้อมดึงวันทำงานจริงจากระบบลงเวลา และปุ่มดูตัวอย่าง/พิมพ์ PDF มาตรฐานบัญชีและสรรพากร
Future<void> showWeeklyPayrollVoucherDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (_) => const _WeeklyPayrollVoucherDialog(),
  );
}

/// เปิดดูตัวอย่าง PDF ใบสำคัญจ่ายค่าแรงรายสัปดาห์ทันทีจากข้อมูลพนักงานและลงเวลาเข้างานปัจจุบัน
Future<void> quickPreviewWeeklyPayrollVoucher(BuildContext context) async {
  try {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    final saturday = monday.add(const Duration(days: 5));
    final rows = await _loadDefaultDailyRows(
      periodStart: monday,
      periodEnd: saturday,
    );
    final docNo = 'PAY-${DateFormat('yyMM').format(now)}-W01';

    final bytes = await WeeklyPayrollVoucherPdfGenerator().generate(
      documentNo: docNo,
      periodStart: monday,
      periodEnd: saturday,
      payDate: saturday,
      rows: rows,
    );

    if (context.mounted) {
      await showAccountingPackPreview(
        context,
        bytes: bytes,
        title: 'ตัวอย่างใบสำคัญจ่ายค่าแรงรายสัปดาห์ ($docNo)',
      );
    }
  } catch (e) {
    if (context.mounted) {
      AlertService.show(
        context: context,
        message: 'สร้างตัวอย่างใบสำคัญจ่ายไม่สำเร็จ: $e',
        type: 'error',
      );
    }
  }
}

Future<List<WeeklyPayrollVoucherRow>> _loadDefaultDailyRows({
  DateTime? periodStart,
  DateTime? periodEnd,
}) async {
  final now = DateTime.now();
  final start = periodStart ??
      DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
  final end = periodEnd ?? start.add(const Duration(days: 5));

  try {
    final db = MySQLService();
    if (!db.isConnected()) await db.connect();
    try {
      await db.ensureColumn('employee_profile', 'full_name', 'VARCHAR(150) NULL');
    } catch (_) {}

    final all = await EmployeeRepository().getAll(activeOnly: true);
    final daily = all.where((e) => e.wageType == 'DAILY').toList();
    if (daily.isNotEmpty) {
      final fullNameMap = <int, String>{};
      try {
        final nameRows = await db.query(
          'SELECT id, full_name FROM employee_profile WHERE is_active = 1',
        );
        for (final r in nameRows) {
          final id = int.tryParse(r['id']?.toString() ?? '');
          final fullName = r['full_name']?.toString().trim() ?? '';
          if (id != null && fullName.isNotEmpty) {
            fullNameMap[id] = fullName;
          }
        }
      } catch (_) {}

      final logsByEmployee = <int, List<AttendanceLog>>{};
      final holidayDates = <String>{};
      Map<int, Map<String, double>> approvedLeavesByEmp = {};
      try {
        final attendanceRepo = AttendanceRepository();
        final logs = await attendanceRepo.getByDateRange(start, end);
        for (final log in logs) {
          logsByEmployee.putIfAbsent(log.employeeId, () => []).add(log);
        }
        approvedLeavesByEmp =
            await attendanceRepo.getApprovedLeaveDaysByDateRange(start, end);
        final holidays =
            await SpecialHolidayRepository().getHolidaysInRange(start, end);
        for (final h in holidays) {
          holidayDates.add(_isoDateKey(h.date));
        }
      } catch (_) {}

      return daily.map((e) {
        final empLogs = logsByEmployee[e.id] ?? const [];
        final workDays = calculateVoucherWorkDaysForLogs(
          empLogs,
          periodEnd: end,
          roleType: e.roleType,
          holidayDates: holidayDates,
          approvedLeaveDaysByDate: approvedLeavesByEmp[e.id] ?? const {},
        );
        final fallbackName = (e.displayName ?? '').trim().isNotEmpty
            ? e.displayName!.trim()
            : (e.employeeCode ?? 'พนักงาน #${e.id}');
        final displayName = fullNameMap[e.id] ?? fallbackName;

        return WeeklyPayrollVoucherRow(
          employeeId: e.id,
          employeeName: displayName,
          idCard: e.idCard ?? '',
          position: WeeklyPayrollVoucherRow.defaultPositionForRole(
            e.roleType,
            e.position ?? '',
          ),
          roleType: e.roleType,
          workDays: workDays,
          dailyWage: e.dailyWage > 0 ? e.dailyWage : 350,
        );
      }).toList();
    }
  } catch (_) {}

  // Fallback ตัวอย่างมาตรฐาน 7 คนตามโครงสร้างร้าน (กรณีเชื่อมต่อ DB ไม่ได้)
  return const [
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 1 (ตัวอย่าง)',
        position: 'พนักงานขาย/บริการหน้าร้าน',
        workDays: 6,
        dailyWage: 350),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 2 (ตัวอย่าง)',
        position: 'พนักงานขาย/บริการหน้าร้าน',
        workDays: 6,
        dailyWage: 350),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 3 (ตัวอย่าง)',
        position: 'พนักงานขาย/บริการหน้าร้าน',
        workDays: 6,
        dailyWage: 350),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 4 (ตัวอย่าง)',
        position: 'พนักงานขาย/บริการหน้าร้าน',
        workDays: 6,
        dailyWage: 350),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 5 (ตัวอย่าง)',
        position: 'พนักงานขาย/บริการหน้าร้าน',
        workDays: 6,
        dailyWage: 340),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 6 (ตัวอย่าง)',
        position: 'พนักงานขับรถขนส่ง',
        workDays: 6,
        dailyWage: 420),
    WeeklyPayrollVoucherRow(
        employeeName: 'พนักงานคนที่ 7 (ตัวอย่าง)',
        position: 'พนักงานขับรถขนส่ง',
        workDays: 6,
        dailyWage: 420),
  ];
}

class _EditableRow {
  final int? employeeId;
  final String roleType;
  final TextEditingController name;
  final TextEditingController idCard;
  final TextEditingController position;
  final TextEditingController days;
  final TextEditingController wage;
  final TextEditingController bonus;
  final TextEditingController deduct;

  _EditableRow(WeeklyPayrollVoucherRow src)
      : employeeId = src.employeeId,
        roleType = src.roleType,
        name = TextEditingController(text: src.employeeName),
        idCard = TextEditingController(text: src.idCard),
        position = TextEditingController(text: src.position),
        days = TextEditingController(text: formatPayrollWorkDays(src.workDays)),
        wage = TextEditingController(text: src.dailyWage.toStringAsFixed(0)),
        bonus = TextEditingController(text: src.bonusOrOt.toStringAsFixed(0)),
        deduct = TextEditingController(text: src.deductions.toStringAsFixed(0));

  WeeklyPayrollVoucherRow toRow() => WeeklyPayrollVoucherRow(
        employeeId: employeeId,
        employeeName: name.text.trim(),
        idCard: idCard.text.trim(),
        position: position.text.trim(),
        roleType: roleType,
        workDays: double.tryParse(days.text.trim()) ?? 0,
        dailyWage: double.tryParse(wage.text.trim()) ?? 0,
        bonusOrOt: double.tryParse(bonus.text.trim()) ?? 0,
        deductions: double.tryParse(deduct.text.trim()) ?? 0,
      );

  void dispose() {
    name.dispose();
    idCard.dispose();
    position.dispose();
    days.dispose();
    wage.dispose();
    bonus.dispose();
    deduct.dispose();
  }
}

class _WeeklyPayrollVoucherDialog extends StatefulWidget {
  const _WeeklyPayrollVoucherDialog();

  @override
  State<_WeeklyPayrollVoucherDialog> createState() =>
      _WeeklyPayrollVoucherDialogState();
}

class _WeeklyPayrollVoucherDialogState
    extends State<_WeeklyPayrollVoucherDialog> {
  final _docNoCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  late DateTime _periodStart;
  late DateTime _periodEnd;
  late DateTime _payDate;
  List<_EditableRow> _rows = [];
  bool _loading = true;
  bool _syncingAttendance = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _periodStart = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    _periodEnd = _periodStart.add(const Duration(days: 5));
    _payDate = _periodEnd;
    _docNoCtrl.text = 'PAY-${DateFormat('yyMM').format(now)}-W01';
    _initRows();
  }

  Future<void> _initRows() async {
    final defaults = await _loadDefaultDailyRows(
      periodStart: _periodStart,
      periodEnd: _periodEnd,
    );
    if (!mounted) return;
    setState(() {
      _rows = defaults.map(_EditableRow.new).toList();
      _loading = false;
    });
  }

  Future<void> _refreshWorkDaysFromAttendance() async {
    if (_syncingAttendance) return;
    setState(() => _syncingAttendance = true);
    try {
      final db = MySQLService();
      if (!db.isConnected()) await db.connect();

      final attendanceRepo = AttendanceRepository();
      final logs = await attendanceRepo.getByDateRange(_periodStart, _periodEnd);
      final approvedLeavesByEmp = await attendanceRepo
          .getApprovedLeaveDaysByDateRange(_periodStart, _periodEnd);
      final holidays = await SpecialHolidayRepository()
          .getHolidaysInRange(_periodStart, _periodEnd);
      final holidayDates = holidays.map((h) => _isoDateKey(h.date)).toSet();

      final logsByEmployee = <int, List<AttendanceLog>>{};
      for (final log in logs) {
        logsByEmployee.putIfAbsent(log.employeeId, () => []).add(log);
      }

      // เตรียม fallback map ชื่อ -> (id, roleType) กรณีแถวไม่มี employeeId
      final empByName = <String, ({int id, String roleType})>{};
      if (_rows.any((r) => r.employeeId == null)) {
        final emps = await EmployeeRepository().getAll(activeOnly: true);
        for (final e in emps) {
          final name = (e.displayName ?? '').trim();
          if (name.isNotEmpty) {
            empByName[name] = (id: e.id, roleType: e.roleType);
          }
        }
      }

      if (!mounted) return;
      setState(() {
        for (final row in _rows) {
          int? empId = row.employeeId;
          String roleType = row.roleType;
          if (empId == null) {
            final match = empByName[row.name.text.trim()];
            if (match != null) {
              empId = match.id;
              roleType = match.roleType;
            }
          }
          if (empId != null) {
            final workDays = calculateVoucherWorkDaysForLogs(
              logsByEmployee[empId] ?? const [],
              periodEnd: _periodEnd,
              roleType: roleType,
              holidayDates: holidayDates,
              approvedLeaveDaysByDate: approvedLeavesByEmp[empId] ?? const {},
            );
            row.days.text = formatPayrollWorkDays(workDays);
          }
        }
      });
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ดึงข้อมูลการเข้างานไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _syncingAttendance = false);
    }
  }

  Future<void> _saveEmployeeIdentityUpdates() async {
    try {
      final db = MySQLService();
      if (!db.isConnected()) await db.connect();
      try {
        await db.ensureColumn(
            'employee_profile', 'full_name', 'VARCHAR(150) NULL');
      } catch (_) {}

      for (final row in _rows) {
        final empId = row.employeeId;
        if (empId == null) continue;
        final fullName = row.name.text.trim();
        final idCard = row.idCard.text.trim();
        if (fullName.isEmpty && idCard.isEmpty) continue;
        await db.execute(
          '''
          UPDATE employee_profile
          SET full_name = IF(:fullName != '', :fullName, full_name),
              id_card = IF(:idCard != '', :idCard, id_card)
          WHERE id = :id
          ''',
          {
            'id': empId,
            'fullName': fullName,
            'idCard': idCard,
          },
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _docNoCtrl.dispose();
    _noteCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _generate({required bool previewOnly}) async {
    final validRows = _rows
        .map((e) => e.toRow())
        .where((r) => r.employeeName.isNotEmpty)
        .toList();
    if (validRows.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุรายชื่อพนักงานอย่างน้อย 1 คน',
        type: 'warning',
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await _saveEmployeeIdentityUpdates();

      final docNo = _docNoCtrl.text.trim().isEmpty
          ? 'PAY-${DateFormat('yyMM').format(DateTime.now())}-W01'
          : _docNoCtrl.text.trim();
      final bytes = await WeeklyPayrollVoucherPdfGenerator().generate(
        documentNo: docNo,
        periodStart: _periodStart,
        periodEnd: _periodEnd,
        payDate: _payDate,
        rows: validRows,
        note: _noteCtrl.text.trim(),
      );

      if (!mounted) return;
      if (previewOnly) {
        await showAccountingPackPreview(
          context,
          bytes: bytes,
          title: 'ตัวอย่างใบสำคัญจ่ายค่าแรงรายสัปดาห์ ($docNo)',
        );
      } else {
        await Printing.layoutPdf(
          name: 'ใบสำคัญจ่ายค่าแรง_$docNo.pdf',
          onLayout: (_) => bytes,
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'สร้างเอกสารไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd/MM/yyyy');
    final totalNet = _rows.fold<double>(0.0, (s, r) => s + r.toRow().netPay);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.payments_outlined, color: Colors.indigo),
          SizedBox(width: 8),
          Text('ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)'),
        ],
      ),
      content: SizedBox(
        width: 960,
        height: 540,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 170,
                        child: TextField(
                          controller: _docNoCtrl,
                          decoration: const InputDecoration(
                            labelText: 'เลขที่เอกสาร',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.date_range, size: 16),
                        label: Text(
                            'งวด: ${fmt.format(_periodStart)} - ${fmt.format(_periodEnd)}'),
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2030),
                            initialDateRange: DateTimeRange(
                                start: _periodStart, end: _periodEnd),
                          );
                          if (picked != null) {
                            setState(() {
                              _periodStart = picked.start;
                              _periodEnd = picked.end;
                              _payDate = picked.end;
                            });
                            await _refreshWorkDaysFromAttendance();
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        icon: _syncingAttendance
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync, size: 16),
                        label: const Text('ดึงวันเข้างาน'),
                        onPressed: _syncingAttendance
                            ? null
                            : _refreshWorkDaysFromAttendance,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _noteCtrl,
                          decoration: const InputDecoration(
                            labelText: 'หมายเหตุท้ายใบสำคัญจ่าย (ถ้ามี)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ดึงวันทำงานอัตโนมัติจากเวลาเข้างานในงวด (เศษตั้งแต่ 0.9 วันปัดเป็น 1 วัน) • แก้ไขชื่อ-นามสกุลจริง/เลขบัตร ปชช. จะบันทึกจำไว้ใช้รอบถัดไปอัตโนมัติ',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      itemCount: _rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final row = _rows[i];
                        return Row(
                          children: [
                            SizedBox(width: 24, child: Text('${i + 1}.')),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: row.name,
                                decoration: const InputDecoration(
                                    labelText: 'ชื่อ-สกุล',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: row.idCard,
                                decoration: const InputDecoration(
                                    labelText: 'เลขบัตร ปชช.',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 66,
                              child: TextField(
                                controller: row.days,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'วัน',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 80,
                              child: TextField(
                                controller: row.wage,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'ค่าแรง/วัน',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 78,
                              child: TextField(
                                controller: row.bonus,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'OT/เพิ่ม',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 78,
                              child: TextField(
                                controller: row.deduct,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                    labelText: 'หัก',
                                    border: OutlineInputBorder(),
                                    isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red, size: 20),
                              onPressed: () {
                                setState(() {
                                  _rows.removeAt(i).dispose();
                                });
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('เพิ่มแถวพนักงาน'),
                        onPressed: () {
                          setState(() {
                            _rows.add(_EditableRow(const WeeklyPayrollVoucherRow(
                              employeeName: '',
                              position: 'พนักงานขาย/บริการหน้าร้าน',
                              roleType: 'REQUESTER',
                              workDays: 6,
                              dailyWage: 350,
                            )));
                          });
                        },
                      ),
                      Text(
                        'ยอดรวมจ่ายสุทธิ: ฿${NumberFormat('#,##0.00').format(totalNet)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.indigo),
                      ),
                    ],
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('ปิด'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('ดูตัวอย่าง (Preview)'),
          onPressed: _busy ? null : () => _generate(previewOnly: true),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.print),
          label: const Text('พิมพ์ใบสำคัญจ่าย'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
          onPressed: _busy ? null : () => _generate(previewOnly: false),
        ),
      ],
    );
  }
}
