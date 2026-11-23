import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../state/hr/attendance_provider.dart';
import '../../../../state/hr/dashboard_attendance_provider.dart';
import '../../../../state/hr/leave_provider.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../models/hr/attendance_log.dart';
import '../../../../services/alert_service.dart';
import '../shared/hr_confirm_dialog.dart';
import 'override_clockin_dialog.dart';
import 'retroactive_attendance_dialog.dart';
import 'temp_leave_timeline.dart';
import 'realtime_duration_text.dart';

/// Employee row widget for the Attendance tab.
/// Extracted from _HrAttendanceTabState._buildEmployeeRow (124 lines).
class AttendanceEmployeeRow extends ConsumerWidget {
  final EmployeeProfile emp;
  final AttendanceLog? log;
  final bool isOnTempLeave;

  const AttendanceEmployeeRow({
    super.key,
    required this.emp,
    required this.log,
    required this.isOnTempLeave,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String status = 'ยังไม่เข้างาน';
    IconData icon = Icons.person_off;
    Color color = Colors.grey;

    final attendanceState = ref.read(attendanceProvider);
    final todayLeave = attendanceState.todayApprovedLeaves
        .where((l) => l.employeeId == emp.id)
        .firstOrNull;

    Widget statusWidget;

    if (log != null) {
      if (log!.clockOut != null) {
        statusWidget = Text('เลิกงานแล้ว (${DateFormat('HH:mm').format(log!.clockOut!)})', style: TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.bold));
        icon = Icons.check_circle_outline;
        color = Colors.blueGrey;
      } else if (isOnTempLeave) {
        final activeOut = log!.latestTempOutTime!;
        final roundNum = log!.activeTempLeaveRound!;
        final roundSuffix = roundNum > 1 ? ' (รอบ $roundNum)' : '';
        statusWidget = RealtimeDurationText(
          startTime: activeOut,
          prefix: 'ออกชั่วคราว$roundSuffix • ออกไป',
          style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
        );
        icon = Icons.pause_circle_filled;
        color = Colors.orange;
      } else {
        statusWidget = Text('เข้างาน (${DateFormat('HH:mm').format(log!.clockIn!)})', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold));
        icon = Icons.check_circle;
        color = Colors.green;
      }
    } else if (todayLeave != null) {
      final leaveLabel = switch (todayLeave.leaveType) {
        'PERSONAL' => 'ลากิจ',
        'SICK' => 'ลาป่วย',
        'VACATION' => 'ลาพักร้อน',
        'MATERNITY' => 'ลาคลอด',
        _ => 'อื่นๆ',
      };
      statusWidget = Text('วันนี้ลา ($leaveLabel)', style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold));
      icon = Icons.beach_access;
      color = Colors.teal;
    } else {
      statusWidget = Text(status, style: TextStyle(color: color, fontWeight: FontWeight.bold));
    }

    final hasTempHistory = log != null && log!.completedTempLeaveRounds > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.2),
            child: Icon(icon, color: color),
          ),
          title: Text(emp.displayName ?? 'ไม่ระบุชื่อ'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              statusWidget,
              if (log != null && todayLeave != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade100,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.amber.shade700, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.warning_amber_rounded, size: 16, color: Colors.amber.shade900),
                        const SizedBox(width: 4),
                        Text(
                          'มีใบลา${todayLeave.leaveFormat == "FULL_DAY" ? "เต็มวัน" : todayLeave.leaveFormat == "HALF_MORNING" ? "ครึ่งวันเช้า" : todayLeave.leaveFormat == "HALF_AFTERNOON" ? "ครึ่งวันบ่าย" : todayLeave.leaveFormat} แต่มารูดเข้างาน',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                        ),
                      ],
                    ),
                  ),
                ),
              if (todayLeave != null && todayLeave.reason != null && todayLeave.reason!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    'หมายเหตุ: ${todayLeave.reason}',
                    style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey),
                  ),
                ),
              if (isOnTempLeave && log != null)
                TempLeaveTimeline(log: log!, isOnTempLeave: true),
            ],
          ),
          isThreeLine: isOnTempLeave || hasTempHistory || (log != null && todayLeave != null),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (log != null &&
                  log!.clockOut == null &&
                  !isOnTempLeave &&
                  log!.canStartNewTempLeave)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await showDialog(
                        context: context,
                        builder: (context) => OverrideClockinDialog(
                          employee: emp,
                          actionType: 'TEMP_LEAVE',
                        ),
                      );
                      ref.invalidate(dashboardAttendanceProvider);
                    },
                    icon: const Icon(Icons.directions_run,
                        size: 16, color: Colors.orange),
                    label: const Text(
                      'ออกชั่วคราว',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.orange,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: Colors.orange.shade400),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              if (isOnTempLeave)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await showDialog(
                        context: context,
                        builder: (context) => OverrideClockinDialog(
                          employee: emp,
                          actionType: 'TEMP_RETURN',
                        ),
                      );
                      ref.invalidate(dashboardAttendanceProvider);
                    },
                    icon: const Icon(Icons.keyboard_return, size: 16),
                    label: const Text(
                      'กลับเข้างาน',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'จัดการลงเวลาให้',
            onSelected: (actionType) async {
              final targetDate = attendanceState.selectedDate;
              Future<void> refreshAll() async {
                await ref.read(attendanceProvider.notifier).loadToday();
                await ref.read(leaveProvider.notifier).loadAllHistory();
                ref.invalidate(dashboardAttendanceProvider);
              }

              if (actionType == 'EDIT_ATTENDANCE_RETROACTIVE' ||
                  actionType == 'HALF_MORNING_WORK' ||
                  actionType == 'HALF_AFTERNOON_WORK' ||
                  actionType == 'FULL_DAY_WORK') {
                final saved = await RetroactiveAttendanceDialog.show(
                  context,
                  employee: emp,
                  targetDate: targetDate,
                  existingLog: log,
                  existingLeave: todayLeave,
                  initialPreset: actionType == 'EDIT_ATTENDANCE_RETROACTIVE'
                      ? null
                      : actionType,
                );
                if (saved && context.mounted) {
                  await refreshAll();
                  if (context.mounted) {
                    AlertService.show(
                      context: context,
                      message:
                          'บันทึกเวลาทำงานและปรับสถานะวันลาของ ${emp.displayName} เรียบร้อย 🟢',
                      type: 'success',
                    );
                  }
                }
              } else if (actionType == 'ADJUST_LEAVE_HALF_AFTERNOON') {
                if (todayLeave != null) {
                  final confirm = await HrConfirmDialog.show(
                    context,
                    title: 'ปรับใบลาเป็นครึ่งวันบ่าย',
                    content: 'พนักงาน "${emp.displayName}" มารูดเข้างานช่วงเช้า\nยืนยันปรับใบลาเป็น "ครึ่งวันบ่าย (0.5 วัน)" ใช่หรือไม่?',
                    actionLabel: 'ยืนยันปรับ 0.5 วัน',
                    actionColor: Colors.orange,
                    actionIcon: Icons.wb_twilight,
                  );
                  if (confirm && context.mounted) {
                    await ref.read(leaveProvider.notifier).updateLeaveFormat(
                      todayLeave.id,
                      'HALF_AFTERNOON',
                      0.5,
                      reason: 'ปรับเป็นครึ่งวันบ่าย (มารูดเข้างานเช้า)',
                    );
                    await refreshAll();
                    if (context.mounted) {
                      AlertService.show(context: context, message: 'ปรับใบลาของ ${emp.displayName} เป็นครึ่งวันบ่ายเรียบร้อย 🟢', type: 'success');
                    }
                  }
                }
              } else if (actionType == 'ADJUST_LEAVE_HALF_MORNING') {
                if (todayLeave != null) {
                  final confirm = await HrConfirmDialog.show(
                    context,
                    title: 'ปรับใบลาเป็นครึ่งวันเช้า',
                    content: 'พนักงาน "${emp.displayName}" มารูดเข้างานช่วงบ่าย\nยืนยันปรับใบลาเป็น "ครึ่งวันเช้า (0.5 วัน)" ใช่หรือไม่?',
                    actionLabel: 'ยืนยันปรับ 0.5 วัน',
                    actionColor: Colors.amber.shade800,
                    actionIcon: Icons.wb_sunny,
                  );
                  if (confirm && context.mounted) {
                    await ref.read(leaveProvider.notifier).updateLeaveFormat(
                      todayLeave.id,
                      'HALF_MORNING',
                      0.5,
                      reason: 'ปรับเป็นครึ่งวันเช้า (มารูดเข้างานบ่าย)',
                    );
                    await refreshAll();
                    if (context.mounted) {
                      AlertService.show(context: context, message: 'ปรับใบลาของ ${emp.displayName} เป็นครึ่งวันเช้าเรียบร้อย 🟢', type: 'success');
                    }
                  }
                }
              } else if (actionType == 'CANCEL_TODAY_LEAVE') {
                if (todayLeave != null) {
                  final confirm = await HrConfirmDialog.show(
                    context,
                    title: 'ยกเลิกใบลาวันนี้ (คืนสิทธิ์วันลา)',
                    content: 'พนักงาน "${emp.displayName}" มาทำงานเต็มวัน\nยืนยันยกเลิกใบลาวันนี้เพื่อคืนสิทธิ์วันลาใช่หรือไม่?',
                    actionLabel: 'ยืนยันยกเลิกใบลา',
                    actionColor: Colors.red,
                    actionIcon: Icons.cancel,
                  );
                  if (confirm && context.mounted) {
                    await ref.read(leaveProvider.notifier).cancel(todayLeave.id);
                    await refreshAll();
                    if (context.mounted) {
                      AlertService.show(context: context, message: 'ยกเลิกใบลาของ ${emp.displayName} เรียบร้อย คืนสิทธิ์วันลาแล้ว 🟢', type: 'success');
                    }
                  }
                }
              } else if (actionType == 'DELETE_TODAY') {
                final confirm = await HrConfirmDialog.show(
                  context,
                  title: 'ล้างข้อมูลการลงเวลาวันที่เลือก',
                  content: 'คุณต้องการล้างข้อมูลการเข้า-ออกงานวันที่ ${DateFormat("dd/MM/yyyy").format(targetDate)} ของ "${emp.displayName}" ใช่หรือไม่?',
                  actionLabel: 'ล้างข้อมูล',
                  actionColor: Colors.red,
                  actionIcon: Icons.delete,
                );
                if (confirm && context.mounted) {
                  try {
                    await ref.read(attendanceProvider.notifier).deleteTodayLog(emp);
                    ref.invalidate(dashboardAttendanceProvider);
                    if (context.mounted) {
                      AlertService.show(context: context, message: 'ล้างข้อมูลของ ${emp.displayName} เรียบร้อยแล้วครับ 🟢', type: 'success');
                    }
                  } catch (e) {
                    if (context.mounted) {
                      AlertService.show(context: context, message: 'เกิดข้อผิดพลาด: $e ❌', type: 'error');
                    }
                  }
                }
              } else {
                if (context.mounted) {
                  await showDialog(
                    context: context,
                    builder: (context) => OverrideClockinDialog(employee: emp, actionType: actionType),
                  );
                  ref.invalidate(dashboardAttendanceProvider);
                }
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'EDIT_ATTENDANCE_RETROACTIVE',
                child: Row(
                  children: [
                    Icon(Icons.edit_calendar, color: Colors.indigo, size: 20),
                    SizedBox(width: 8),
                    Text('แก้ไขเวลาเข้า-ออก / ปรับวันลา'),
                  ],
                ),
              ),
              if (todayLeave != null) ...[
                const PopupMenuItem(
                  value: 'HALF_MORNING_WORK',
                  child: Row(
                    children: [
                      Icon(Icons.wb_twilight, color: Colors.orange, size: 20),
                      SizedBox(width: 8),
                      Text('มาทำงานครึ่งเช้า (ปรับลาบ่าย 0.5 วัน + ลงเวลา)'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'HALF_AFTERNOON_WORK',
                  child: Row(
                    children: [
                      Icon(Icons.wb_sunny, color: Colors.amber, size: 20),
                      SizedBox(width: 8),
                      Text('มาทำงานครึ่งบ่าย (ปรับลาเช้า 0.5 วัน + ลงเวลา)'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'FULL_DAY_WORK',
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline, color: Colors.green, size: 20),
                      SizedBox(width: 8),
                      Text('มาทำงานเต็มวัน (ยกเลิกใบลา + ลงเวลา)'),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
              ],
              if (log == null)
                const PopupMenuItem(value: 'IN', child: Text('เข้างาน')),
              if (log != null && log!.clockOut == null && !isOnTempLeave && log!.canStartNewTempLeave)
                const PopupMenuItem(value: 'OUT', child: Text('ออกงาน')),
              if (log != null && log!.clockOut == null && !isOnTempLeave && log!.canStartNewTempLeave)
                const PopupMenuItem(value: 'TEMP_LEAVE', child: Text('ออกชั่วคราว')),
              if (isOnTempLeave)
                const PopupMenuItem(value: 'TEMP_RETURN', child: Text('กลับเข้างาน')),
              if (log != null)
                const PopupMenuItem(
                  value: 'DELETE_TODAY',
                  child: Text('ล้างข้อมูลวันนี้ (ใช้ทดสอบ)', style: TextStyle(color: Colors.red)),
                ),
            ],
          ),
            ],
          ),
        ),
        if (hasTempHistory)
          TempLeaveTimeline(log: log!, isOnTempLeave: false),
      ],
    );
  }
}
