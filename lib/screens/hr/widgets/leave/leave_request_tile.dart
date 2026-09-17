import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../models/hr/leave_request.dart';
import '../shared/hr_status_badge.dart';
import '../shared/hr_approve_reject_buttons.dart';
import '../shared/hr_confirm_dialog.dart';
import '../../../../state/hr/leave_provider.dart';
import '../../../../utils/snackbar_utils.dart';
import '../../utils/hr_status_utils.dart';

/// List tile widget for a single leave request.
/// Extracted from HrLeaveTab itemBuilder.
class LeaveRequestTile extends ConsumerWidget {
  final LeaveRequest req;
  final void Function(LeaveRequest) onApprove;
  final void Function(LeaveRequest) onReject;

  const LeaveRequestTile({
    super.key,
    required this.req,
    required this.onApprove,
    required this.onReject,
  });

  static String _formatLeaveType(String type) {
    return switch (type) {
      'PERSONAL' => 'ลากิจ',
      'SICK' => 'ลาป่วย',
      'VACATION' => 'ลาพักร้อน',
      'MATERNITY' => 'ลาคลอด',
      _ => 'อื่นๆ',
    };
  }

  static String _formatLeaveFormat(String format) {
    return switch (format) {
      'FULL_DAY' => 'เต็มวัน',
      'HALF_MORNING' => 'ครึ่งวันเช้า',
      'HALF_AFTERNOON' => 'ครึ่งวันบ่าย',
      'HOURLY' => 'ระบุเวลา',
      _ => format,
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');
    final dateOnlyFormat = DateFormat('dd/MM/yyyy');
    final statusColor = HrStatusUtils.getStatusColor(req.status);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: statusColor.withValues(alpha: 0.1),
        child: Icon(
          req.status == 'APPROVED'
              ? Icons.check_circle
              : req.status == 'REJECTED'
                  ? Icons.cancel
                  : Icons.description,
          color: statusColor,
        ),
      ),
      title: Row(
        children: [
          Text(
            req.employeeName ?? 'พนักงาน (ID: ${req.employeeId})',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 8),
          HrStatusBadge(status: req.status, type: HrItemType.leave),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          Text('${_formatLeaveType(req.leaveType)} (${_formatLeaveFormat(req.leaveFormat)}) - ${req.totalDays} วัน'),
          if (req.leaveFormat == 'HOURLY')
            Text('เวลา: ${dateFormat.format(req.startDate)} - ${dateFormat.format(req.endDate)}')
          else
            Text('วันที่: ${dateOnlyFormat.format(req.startDate)} - ${dateOnlyFormat.format(req.endDate)}'),
          if (req.reason != null && req.reason!.isNotEmpty)
            Text('เหตุผล: ${req.reason}', style: const TextStyle(fontStyle: FontStyle.italic)),
          if (req.status == 'REJECTED' && req.rejectReason != null && req.rejectReason!.isNotEmpty)
            Text('เหตุผลที่ปฏิเสธ: ${req.rejectReason}',
                style: const TextStyle(color: Colors.red, fontStyle: FontStyle.italic)),
          Text(
            'ยื่นเมื่อ: ${dateFormat.format(req.createdAt ?? DateTime.now())}',
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
      trailing: req.status == 'PENDING'
          ? HrApproveRejectButtons(
              onApprove: () => onApprove(req),
              onReject: () => onReject(req),
            )
          : req.status == 'APPROVED'
              ? PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  tooltip: 'ปรับเปลี่ยนใบลา / จัดการ',
                  onSelected: (action) async {
                    if (action == 'HALF_AFTERNOON') {
                      final confirm = await HrConfirmDialog.show(
                        context,
                        title: 'ปรับเป็นลาครึ่งวันบ่าย',
                        content: 'ยืนยันปรับใบลาของ "${req.employeeName ?? "พนักงาน"}" เป็น "ครึ่งวันบ่าย (0.5 วัน)" ใช่หรือไม่?\n(สำหรับกรณีพนักงานมาทำงานช่วงเช้า)',
                        actionLabel: 'ยืนยันปรับ 0.5 วัน',
                        actionColor: Colors.orange,
                        actionIcon: Icons.wb_twilight,
                      );
                      if (confirm && context.mounted) {
                        await ref.read(leaveProvider.notifier).updateLeaveFormat(
                          req.id,
                          'HALF_AFTERNOON',
                          0.5,
                          reason: 'ปรับเป็นครึ่งวันบ่าย (มาทำงานเช้า)',
                        );
                        if (context.mounted) {
                          SnackbarUtils.showLeft(context, 'ปรับเป็นลาครึ่งวันบ่าย (0.5 วัน) เรียบร้อย');
                        }
                      }
                    } else if (action == 'HALF_MORNING') {
                      final confirm = await HrConfirmDialog.show(
                        context,
                        title: 'ปรับเป็นลาครึ่งวันเช้า',
                        content: 'ยืนยันปรับใบลาของ "${req.employeeName ?? "พนักงาน"}" เป็น "ครึ่งวันเช้า (0.5 วัน)" ใช่หรือไม่?\n(สำหรับกรณีพนักงานมาทำงานช่วงบ่าย)',
                        actionLabel: 'ยืนยันปรับ 0.5 วัน',
                        actionColor: Colors.amber.shade800,
                        actionIcon: Icons.wb_sunny,
                      );
                      if (confirm && context.mounted) {
                        await ref.read(leaveProvider.notifier).updateLeaveFormat(
                          req.id,
                          'HALF_MORNING',
                          0.5,
                          reason: 'ปรับเป็นครึ่งวันเช้า (มาทำงานบ่าย)',
                        );
                        if (context.mounted) {
                          SnackbarUtils.showLeft(context, 'ปรับเป็นลาครึ่งวันเช้า (0.5 วัน) เรียบร้อย');
                        }
                      }
                    } else if (action == 'FULL_DAY') {
                      final confirm = await HrConfirmDialog.show(
                        context,
                        title: 'ปรับเป็นลาเต็มวัน',
                        content: 'ยืนยันปรับใบลาของ "${req.employeeName ?? "พนักงาน"}" เป็น "เต็มวัน (1.0 วัน)" ใช่หรือไม่?',
                        actionLabel: 'ยืนยันปรับ 1.0 วัน',
                        actionColor: Colors.teal,
                        actionIcon: Icons.calendar_today,
                      );
                      if (confirm && context.mounted) {
                        await ref.read(leaveProvider.notifier).updateLeaveFormat(
                          req.id,
                          'FULL_DAY',
                          1.0,
                          reason: 'ปรับเป็นเต็มวัน (1.0 วัน)',
                        );
                        if (context.mounted) {
                          SnackbarUtils.showLeft(context, 'ปรับเป็นลาเต็มวัน (1.0 วัน) เรียบร้อย');
                        }
                      }
                    } else if (action == 'CANCEL') {
                      final confirm = await HrConfirmDialog.show(
                        context,
                        title: 'ยกเลิกใบลา (คืนสิทธิ์วันลา)',
                        content: 'ยืนยันยกเลิกใบลาของ "${req.employeeName ?? "พนักงาน"}" ใช่หรือไม่?\n(ระบบจะคืนสิทธิ์วันลา และพนักงานจะได้รับค่าแรงตามการมาทำงานจริงเต็มวัน)',
                        actionLabel: 'ยืนยันยกเลิกใบลา',
                        actionColor: Colors.red,
                        actionIcon: Icons.cancel,
                      );
                      if (confirm && context.mounted) {
                        await ref.read(leaveProvider.notifier).cancel(req.id);
                        if (context.mounted) {
                          SnackbarUtils.showLeft(context, 'ยกเลิกใบลาเรียบร้อย คืนสิทธิ์วันลาแล้ว');
                        }
                      }
                    }
                  },
                  itemBuilder: (context) => [
                    if (req.leaveFormat != 'HALF_AFTERNOON')
                      const PopupMenuItem(
                        value: 'HALF_AFTERNOON',
                        child: Row(
                          children: [
                            Icon(Icons.wb_twilight, color: Colors.orange, size: 20),
                            SizedBox(width: 8),
                            Text('ปรับเป็นลาครึ่งวันบ่าย (มาทำงานเช้า)'),
                          ],
                        ),
                      ),
                    if (req.leaveFormat != 'HALF_MORNING')
                      const PopupMenuItem(
                        value: 'HALF_MORNING',
                        child: Row(
                          children: [
                            Icon(Icons.wb_sunny, color: Colors.amber, size: 20),
                            SizedBox(width: 8),
                            Text('ปรับเป็นลาครึ่งวันเช้า (มาทำงานบ่าย)'),
                          ],
                        ),
                      ),
                    if (req.leaveFormat != 'FULL_DAY')
                      const PopupMenuItem(
                        value: 'FULL_DAY',
                        child: Row(
                          children: [
                            Icon(Icons.calendar_today, color: Colors.teal, size: 20),
                            SizedBox(width: 8),
                            Text('ปรับเป็นลาเต็มวัน (1.0 วัน)'),
                          ],
                        ),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'CANCEL',
                      child: Row(
                        children: [
                          Icon(Icons.cancel_outlined, color: Colors.red, size: 20),
                          SizedBox(width: 8),
                          Text('ยกเลิกใบลา (มาทำงานทั้งวัน ไม่ลาแล้ว)', style: TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                )
              : null,
    );
  }
}
