import 'package:pos_desktop/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';

import 'tabs/hr_attendance_tab.dart';
import 'tabs/hr_employee_tab.dart';
import 'tabs/hr_leave_tab.dart';
import 'tabs/hr_advance_tab.dart';
import 'tabs/hr_payroll_tab.dart';
import 'tabs/hr_summary_tab.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/auth_provider.dart';
import '../../state/hr/attendance_provider.dart';
import '../../state/hr/advance_provider.dart';
import '../../state/hr/leave_provider.dart';
import '../../state/hr/dashboard_attendance_provider.dart';

// Extracted widget
import 'widgets/attendance/payday_alert_banner.dart';

class HrScreen extends ConsumerStatefulWidget {
  const HrScreen({super.key});

  @override
  ConsumerState<HrScreen> createState() => _HrScreenState();
}

class _HrScreenState extends ConsumerState<HrScreen> {
  bool _isSyncing = false;

  Future<void> _manualSync() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    try {
      if (mounted) {
        await Future.wait([
          ref.read(attendanceProvider.notifier).loadToday(),
          ref.read(advanceProvider.notifier).loadPending(),
          ref.read(advanceProvider.notifier).loadAllHistory(),
          ref.read(leaveProvider.notifier).loadPending(),
          ref.read(leaveProvider.notifier).loadAllHistory(),
        ]);
        ref.invalidate(dashboardAttendanceProvider);
        final attendanceError = ref.read(attendanceProvider).error;
        if (attendanceError != null) {
          throw StateError(attendanceError);
        }
        if (!mounted) return;
        SnackbarUtils.showLeft(context, 'รีเฟรชข้อมูลเรียบร้อยแล้ว');
      }
    } catch (e) {
      if (mounted) {
        SnackbarUtils.showLeft(context, 'เกิดข้อผิดพลาดในการซิงค์: $e',
            isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);

    final List<Tab> tabs = [
      if (auth.hasSubPermission('access_hr_menu', 'hr_summary'))
        const Tab(icon: Icon(Icons.dashboard), text: 'ภาพรวม'),
      if (auth.hasSubPermission('access_hr_menu', 'hr_employees'))
        const Tab(icon: Icon(Icons.people), text: 'พนักงาน'),
      if (auth.hasSubPermission('access_hr_menu', 'hr_attendance'))
        const Tab(icon: Icon(Icons.access_time), text: 'ลงเวลา (Attendance)'),
      if (auth.hasSubPermission('access_hr_menu', 'hr_leave'))
        const Tab(icon: Icon(Icons.event_note), text: 'วันลา'),
      if (auth.hasSubPermission('access_hr_menu', 'hr_advance'))
        const Tab(icon: Icon(Icons.money), text: 'เบิกล่วงหน้า'),
      if (auth.hasSubPermission('access_hr_menu', 'hr_payroll'))
        const Tab(icon: Icon(Icons.receipt_long), text: 'เงินเดือน (Payroll)'),
    ];

    final List<Widget> tabViews = [
      if (auth.hasSubPermission('access_hr_menu', 'hr_summary'))
        const HrSummaryTab(),
      if (auth.hasSubPermission('access_hr_menu', 'hr_employees'))
        const HrEmployeeTab(),
      if (auth.hasSubPermission('access_hr_menu', 'hr_attendance'))
        const HrAttendanceTab(),
      if (auth.hasSubPermission('access_hr_menu', 'hr_leave'))
        const HrLeaveTab(),
      if (auth.hasSubPermission('access_hr_menu', 'hr_advance'))
        const HrAdvanceTab(),
      if (auth.hasSubPermission('access_hr_menu', 'hr_payroll'))
        const HrPayrollTab(),
    ];

    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('ระบบบริหารทรัพยากรบุคคล (HR & Payroll)'),
        ),
        body: const Center(
          child: Text(
            'ยังไม่ได้รับสิทธิ์เข้าถึงแท็บใดในหมวดบุคคล (HR)',
            style: TextStyle(fontSize: 16, color: Colors.grey),
          ),
        ),
      );
    }

    return DefaultTabController(
      key: ValueKey('hr_tabs_${tabs.length}'),
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('ระบบบริหารทรัพยากรบุคคล (HR & Payroll)'),
          actions: [
            _isSyncing
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      ),
                    ),
                  )
                : IconButton(
                    icon: const Icon(Icons.sync),
                    tooltip: 'รีเฟรชข้อมูลทั้งหมด',
                    onPressed: _manualSync,
                  ),
          ],
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white.withValues(alpha: 0.65),
            indicatorColor: Colors.white,
            tabs: tabs,
          ),
        ),
        body: Column(
          children: [
            // ✅ Extracted PaydayAlertBanner widget
            const PaydayAlertBanner(),

            Expanded(
              child: TabBarView(
                children: tabViews,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
