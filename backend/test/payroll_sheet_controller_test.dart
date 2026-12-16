import 'dart:convert';

import 'package:backend/controllers/payroll_sheet_controller.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('PayrollCalendarHelper', () {
    test('computes 5 Mon-Sat weeks for January 2027 (Saturdays: 02,09,16,23,30)',
        () {
      final weeks = PayrollCalendarHelper.computeWeeksForMonth(2027, 1);
      expect(weeks.length, 5);
      expect(weeks.first, {
        'week_no': 1,
        'start_date': '2026-12-28',
        'end_date': '2027-01-02',
        'pay_date': '2027-01-02',
      });
      expect(weeks.last, {
        'week_no': 5,
        'start_date': '2027-01-25',
        'end_date': '2027-01-30',
        'pay_date': '2027-01-30',
      });
    });

    test('computes 4 Mon-Sat weeks for February 2027 (Saturdays: 06,13,20,27)',
        () {
      final weeks = PayrollCalendarHelper.computeWeeksForMonth(2027, 2);
      expect(weeks.length, 4);
      expect(weeks.first['start_date'], '2027-02-01');
      expect(weeks.first['end_date'], '2027-02-06');
      expect(weeks.last['start_date'], '2027-02-22');
      expect(weeks.last['end_date'], '2027-02-27');
    });

    test('resolves company schema for 2027+ and shop schema for 2026', () {
      expect(
        PayrollCalendarHelper.resolveSchema(yearMonth: '2027-01'),
        'sorborikan_company',
      );
      expect(
        PayrollCalendarHelper.resolveSchema(yearMonth: '2026-12'),
        'sorborikan',
      );
      expect(
        PayrollCalendarHelper.resolveSchema(
          entity: 'company',
          yearMonth: '2026-12',
        ),
        'sorborikan_company',
      );
    });

    test('computes SSO Section 33 using 1,650–17,500 THB band (83–875 THB)',
        () {
      expect(
        PayrollCalendarHelper.computeSsoContribution(0, isSocialSecurity: true),
        0.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(1000,
            isSocialSecurity: true),
        83.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(11200,
            isSocialSecurity: true),
        560.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(15000,
            isSocialSecurity: true),
        750.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(17500,
            isSocialSecurity: true),
        875.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(25000,
            isSocialSecurity: true),
        875.0,
      );
      expect(
        PayrollCalendarHelper.computeSsoContribution(25000,
            isSocialSecurity: false),
        0.0,
      );
    });
  });

  group('PayrollSheetController authorization', () {
    test('rejects non-HR JWT role (driver) with 403', () async {
      final controller = PayrollSheetController(
        connectionFactory: () async => throw StateError('DB must not be called'),
        qualifySchema: false,
      );
      final req = Request(
        'GET',
        Uri.parse('http://localhost/2027-01'),
        context: {
          'user': {'id': '9', 'username': 'drv1', 'role': 'driver'},
        },
      );
      final res = await controller.router.call(req);
      expect(res.statusCode, 403);
      final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
      expect(body['status'], 'error');
    });

    test('validates year_month format before DB query for admin JWT', () async {
      final controller = PayrollSheetController(
        connectionFactory: () async => throw StateError('DB must not be called'),
        qualifySchema: false,
      );
      final req = Request(
        'GET',
        Uri.parse('http://localhost/2027-99'),
        context: {
          'user': {'id': '1', 'username': 'owner', 'role': 'admin'},
        },
      );
      final res = await controller.router.call(req);
      expect(res.statusCode, 400);
    });
  });
}
