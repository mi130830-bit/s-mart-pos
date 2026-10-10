import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pos_desktop/models/hr/employee_profile.dart';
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
