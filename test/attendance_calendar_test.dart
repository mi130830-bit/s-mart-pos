import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pos_desktop/models/hr/employee_profile.dart';
import 'package:pos_desktop/models/hr/leave_request.dart';
import 'package:pos_desktop/screens/hr/widgets/summary/hr_attendance_overview_calendar.dart';
import 'package:pos_desktop/screens/hr/widgets/summary/hr_attendance_calendar.dart';
import 'package:pos_desktop/services/hr/attendance_report_service.dart';

void main() {
  setUpAll(() => initializeDateFormatting('th'));
  final employee = EmployeeProfile(
      id: 1,
      displayName: 'Test employee',
      roleType: 'DRIVER',
      wageType: 'DAILY',
      hireDate: DateTime(2020));
  testWidgets('Overview defaults to everyone and opens individual detail',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final people = List.generate(
        6,
        (i) => EmployeeProfile(
            id: i + 1,
            displayName: 'Employee ${i + 1}',
            roleType: 'DRIVER',
            wageType: 'DAILY'));
    final loaded = <int>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HrAttendanceCalendar(
      loadEmployees: () async => people,
      loadReport: (person, start, end) async {
        loaded.add(person.id);
        return [
          AttendanceReportDay(
              date: start,
              leaves: person.id == 2
                  ? [
                      LeaveRequest(
                          id: 1,
                          employeeId: 2,
                          leaveType: 'PERSONAL',
                          startDate: start,
                          endDate: start,
                          totalDays: 1,
                          status: 'APPROVED')
                    ]
                  : [],
              leaveByType: person.id == 2 ? {'PERSONAL': 1} : {},
              eligible: true,
              future: false,
              today: false,
              absent: person.id == 2 ? 0 : 1)
        ];
      },
    )))));
    await tester.pumpAndSettle();
    expect(loaded, [1, 2, 3, 4, 5, 6]);
    expect(find.byType(HrAttendanceOverviewCalendar), findsOneWidget);
    expect(find.text('+2 คน'), findsOneWidget);
    expect(find.textContaining('คน-วัน'), findsNothing);
    expect(find.textContaining(RegExp(r'^มาทำงาน \d')), findsNothing);
    expect(find.text('ลา'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('overview-day-1')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Employee 6'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Employee 2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ลากิจ (เต็มวัน)'), findsOneWidget);
    await tester.tap(find.text('ปิด'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Employee 2').last);
    await tester.pumpAndSettle();
    expect(find.byType(HrAttendanceOverviewCalendar), findsNothing);
    expect(find.textContaining(RegExp(r'^มาทำงาน \d')), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ทุกคน (ภาพรวม)').last);
    await tester.pumpAndSettle();
    expect(find.byType(HrAttendanceOverviewCalendar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Calendar fits compact and wide layouts and switches filters',
      (tester) async {
    for (final width in [800.0, 1400.0]) {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: HrAttendanceCalendar(
        key: ValueKey(width),
        loadEmployees: () async => [employee],
        loadReport: (emp, start, end) async =>
            AttendanceReportService.calculate(
                employee: emp,
                start: start,
                end: end,
                now: DateTime.now(),
                logs: [],
                leaves: [],
                holidays: []),
      )))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('ปฏิทินวันขาดและวันลา'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'ทั้งหมด'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('เดือนก่อน'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  testWidgets('Load failure displays error without absence totals',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HrAttendanceCalendar(
      loadEmployees: () async => [employee],
      loadReport: (employee, start, end) async => throw StateError('offline'),
    )))));
    await tester.pumpAndSettle();
    expect(find.textContaining('โหลดข้อมูลไม่สำเร็จ'), findsOneWidget);
    expect(find.textContaining('ขาด 0.00 วัน'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
