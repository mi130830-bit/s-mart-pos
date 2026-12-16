import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../db_config.dart';

/// Pure calendar & statutory Social Security helper for monthly payroll sheets.
class PayrollCalendarHelper {
  const PayrollCalendarHelper._();

  static const double ssoMinWageBase = 1650.0;
  static const double ssoMaxWageBase = 17500.0; // B.E. 2569–2571 Ministerial Reg.
  static const double ssoRate = 0.05;

  static final RegExp yearMonthPattern = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$');

  static ({int year, int month})? parseYearMonth(String raw) {
    final match = yearMonthPattern.firstMatch(raw.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    if (year < 2020 || year > 2100) return null;
    return (year: year, month: month);
  }

  /// Computes statutory Section 33 Social Security contribution (5% on 1,650–17,500 THB -> 83–875 THB).
  static double computeSsoContribution(
    double grossWage, {
    required bool isSocialSecurity,
  }) {
    if (!isSocialSecurity || grossWage <= 0) return 0.0;
    final clamped = grossWage.clamp(ssoMinWageBase, ssoMaxWageBase);
    return (clamped * ssoRate).roundToDouble();
  }

  /// Returns every Monday–Saturday period whose Saturday falls in [year]-[month].
  static List<Map<String, dynamic>> computeWeeksForMonth(int year, int month) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final weeks = <Map<String, dynamic>>[];
    int weekNo = 0;
    for (int day = 1; day <= lastDay; day++) {
      final date = DateTime(year, month, day);
      if (date.weekday == DateTime.saturday) {
        weekNo++;
        final monday = date.subtract(const Duration(days: 5));
        weeks.add({
          'week_no': weekNo,
          'start_date': formatIsoDate(monday),
          'end_date': formatIsoDate(date),
          'pay_date': formatIsoDate(date),
        });
      }
    }
    return weeks;
  }

  static String formatIsoDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static String docPrefixForMonth(int year, int month) {
    final beYear = year + 543;
    return 'WP-$beYear-${month.toString().padLeft(2, '0')}';
  }

  static String defaultEntityForYearMonth(String yearMonth) {
    return yearMonth.compareTo('2027-01') >= 0 ? 'company' : 'shop';
  }

  static String resolveSchema({String? entity, String? yearMonth}) {
    final normalized = (entity ?? '').trim().toLowerCase();
    if (normalized == 'company' || normalized == 'sorborikan_company') {
      return 'sorborikan_company';
    }
    if (normalized == 'shop' || normalized == 'sorborikan') {
      return 'sorborikan';
    }
    if (yearMonth != null && yearMonth.compareTo('2027-01') >= 0) {
      return 'sorborikan_company';
    }
    return 'sorborikan';
  }

  static String entityNameForSchema(String schema) {
    return schema == 'sorborikan_company' ? 'company' : 'shop';
  }

  static String defaultPositionForRole(String roleType, String currentPos) {
    final trimmed = currentPos.trim();
    if (trimmed.isNotEmpty && trimmed != '-') return trimmed;
    switch (roleType.toUpperCase()) {
      case 'DRIVER':
        return 'พนักงานขับรถและปฏิบัติการคลังสินค้า';
      case 'GAS_STATION':
        return 'พนักงานบริการหน้าลาน (สถานีบริการน้ำมัน)';
      case 'CASHIER':
        return 'พนักงานขายและบริการลูกค้า';
      default:
        return 'พนักงาน';
    }
  }
}

/// Synced monthly payroll sheet registry shared by the Web Generator and POS Desktop.
class PayrollSheetController {
  PayrollSheetController({
    Future<dynamic> Function()? connectionFactory,
    bool qualifySchema = true,
  })  : _connectionFactory = connectionFactory ?? (() => DbConfig().connection),
        _qualifySchema = qualifySchema;

  final Future<dynamic> Function() _connectionFactory;
  final bool _qualifySchema;

  static const Set<String> _allowedJwtRoles = {
    'admin',
    'owner',
    'manager',
    'hr',
  };

  static final Set<String> _ensuredSchemas = <String>{};
  static final Map<String, bool> _fullNameColumnCache = <String, bool>{};

  Router get router {
    final router = Router();
    router.get('/', _listYearSheets);
    router.get('/<yearMonth>', _getMonthSheet);
    router.post('/generate', _generateMonthSheet);
    router.post('/<yearMonth>/summary', _saveOrResetSummary);
    return router;
  }

  bool _isAllowedRole(Request request) {
    final user = request.context['user'];
    if (user is Map) {
      final role = (user['role']?.toString() ?? '').trim().toLowerCase();
      return _allowedJwtRoles.contains(role);
    }
    return true;
  }

  String _actorLabel(Request request, Map<String, dynamic>? body) {
    final user = request.context['user'];
    if (user is Map) {
      final empName = (user['employee_name']?.toString() ?? '').trim();
      if (empName.isNotEmpty) return empName;
      final username = (user['username']?.toString() ?? '').trim();
      if (username.isNotEmpty) return username;
    }
    final fromBody = (body?['created_by']?.toString() ?? '').trim();
    return fromBody.isNotEmpty ? fromBody : 'ฝ่ายบุคคล / ผู้บริหาร';
  }

  String _table(String schema, String tableName) {
    if (!_qualifySchema) return '`$tableName`';
    return '`$schema`.`$tableName`';
  }

  Future<void> _ensureItemColumn(
    dynamic conn,
    String schema,
    String column,
    String definition,
  ) async {
    final res = await conn.execute(
      '''
      SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
      WHERE TABLE_SCHEMA = ${_qualifySchema ? ':schema' : 'DATABASE()'}
        AND TABLE_NAME = 'monthly_payroll_sheet_item'
        AND COLUMN_NAME = :col
      ''',
      {
        if (_qualifySchema) 'schema': schema,
        'col': column,
      },
    );
    if ((res.rows.first.colByName('cnt')?.toString() ?? '0') != '0') return;
    final itemTable = _table(schema, 'monthly_payroll_sheet_item');
    await conn.execute('ALTER TABLE $itemTable ADD COLUMN `$column` $definition');
  }

  Future<void> _ensureSchemaTables(dynamic conn, String schema) async {
    final cacheKey = _qualifySchema ? schema : '_default';
    if (_ensuredSchemas.contains(cacheKey)) return;

    final sheetTable = _table(schema, 'monthly_payroll_sheet');
    final itemTable = _table(schema, 'monthly_payroll_sheet_item');

    await conn.execute('''
      CREATE TABLE IF NOT EXISTS $sheetTable (
        id INT AUTO_INCREMENT PRIMARY KEY,
        `year_month` CHAR(7) NOT NULL,
        sheet_doc_prefix VARCHAR(32) NOT NULL,
        weeks_json TEXT NOT NULL,
        employee_count INT NOT NULL DEFAULT 0,
        created_source VARCHAR(20) NOT NULL DEFAULT 'WEB',
        created_by VARCHAR(100) NULL,
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        UNIQUE KEY uq_monthly_payroll_sheet_ym (`year_month`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS $itemTable (
        id INT AUTO_INCREMENT PRIMARY KEY,
        sheet_id INT NOT NULL,
        employee_id INT NOT NULL,
        doc_no VARCHAR(40) NOT NULL,
        employee_code VARCHAR(30) NOT NULL,
        employee_name VARCHAR(150) NOT NULL,
        id_card VARCHAR(20) NOT NULL DEFAULT '',
        position VARCHAR(100) NOT NULL DEFAULT '',
        wage_type VARCHAR(20) NOT NULL DEFAULT 'DAILY',
        pay_cycle VARCHAR(20) NOT NULL DEFAULT 'WEEKLY',
        rate_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        is_social_security TINYINT(1) NOT NULL DEFAULT 1,
        sort_order INT NOT NULL DEFAULT 0,
        auto_work_days DECIMAL(6,2) NOT NULL DEFAULT 0.00,
        work_days DECIMAL(6,2) NOT NULL DEFAULT 0.00,
        regular_pay DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        ot_or_extra DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        sso_employee DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        sso_employer DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        wht_pnd1 DECIMAL(12,2) NOT NULL DEFAULT 0.00,
        is_overridden TINYINT(1) NOT NULL DEFAULT 0,
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY uq_payroll_sheet_emp (sheet_id, employee_id),
        KEY idx_payroll_sheet_id (sheet_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');

    await _ensureItemColumn(
      conn, schema, 'auto_work_days', 'DECIMAL(6,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'work_days', 'DECIMAL(6,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'regular_pay', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'ot_or_extra', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'sso_employee', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'sso_employer', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'wht_pnd1', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00',
    );
    await _ensureItemColumn(
      conn, schema, 'is_overridden', 'TINYINT(1) NOT NULL DEFAULT 0',
    );

    _ensuredSchemas.add(cacheKey);
  }

  Future<bool> _hasFullNameColumn(dynamic conn, String schema) async {
    final cacheKey = _qualifySchema ? schema : '_default';
    if (_fullNameColumnCache.containsKey(cacheKey)) {
      return _fullNameColumnCache[cacheKey]!;
    }
    try {
      final result = await conn.execute(
        '''
        SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = ${_qualifySchema ? ':schema' : 'DATABASE()'}
          AND TABLE_NAME = 'employee_profile'
          AND COLUMN_NAME = 'full_name'
        ''',
        _qualifySchema ? {'schema': schema} : {},
      );
      final exists =
          (result.rows.first.colByName('cnt')?.toString() ?? '0') != '0';
      _fullNameColumnCache[cacheKey] = exists;
      return exists;
    } catch (_) {
      return false;
    }
  }

  Future<Map<int, ({double workDays, double regularPay, double extraPay, bool fromPayroll})>>
      _computePosAutoMetrics(
    dynamic conn, {
    required String schema,
    required int year,
    required int month,
    required List<dynamic> weeks,
  }) async {
    final mm = month.toString().padLeft(2, '0');
    final lastDay = DateTime(year, month + 1, 0).day;
    final monthStart = '$year-$mm-01';
    final monthEnd = '$year-$mm-${lastDay.toString().padLeft(2, '0')}';

    String attStart = monthStart;
    String attEnd = monthEnd;
    if (weeks.isNotEmpty) {
      final first = weeks.first;
      final last = weeks.last;
      if (first is Map && first['start_date'] != null) {
        attStart = first['start_date'].toString();
      }
      if (last is Map && last['end_date'] != null) {
        attEnd = last['end_date'].toString();
      }
    }

    final result = <int, ({double workDays, double regularPay, double extraPay, bool fromPayroll})>{};

    // Priority 1: recorded payroll_record rows whose period_end falls in 1..lastDay
    try {
      final prTable = _table(schema, 'payroll_record');
      final prRes = await conn.execute(
        '''
        SELECT employee_id,
               SUM(COALESCE(work_days, 0)) AS w_days,
               SUM(COALESCE(daily_wage_total, 0) + COALESCE(base_salary, 0)) AS reg_pay,
               SUM(COALESCE(overtime_pay, 0) + COALESCE(bonus, 0) + COALESCE(trip_total_fee, 0)) AS extra_pay
        FROM $prTable
        WHERE period_end >= :mStart AND period_end <= :mEnd
        GROUP BY employee_id
        ''',
        {'mStart': monthStart, 'mEnd': monthEnd},
      );
      for (final r in prRes.rows) {
        final empId = int.tryParse(r.colByName('employee_id')?.toString() ?? '') ?? 0;
        if (empId <= 0) continue;
        result[empId] = (
          workDays: double.tryParse(r.colByName('w_days')?.toString() ?? '') ?? 0.0,
          regularPay: double.tryParse(r.colByName('reg_pay')?.toString() ?? '') ?? 0.0,
          extraPay: double.tryParse(r.colByName('extra_pay')?.toString() ?? '') ?? 0.0,
          fromPayroll: true,
        );
      }
    } catch (_) {}

    // Priority 2: fallback to attendance_log distinct clocked-in dates
    try {
      final attTable = _table(schema, 'attendance_log');
      final attRes = await conn.execute(
        '''
        SELECT employee_id, COUNT(DISTINCT `date`) AS att_days
        FROM $attTable
        WHERE clock_in IS NOT NULL
          AND COALESCE(status, '') != 'ABSENT'
          AND `date` >= :attStart AND `date` <= :attEnd
        GROUP BY employee_id
        ''',
        {'attStart': attStart, 'attEnd': attEnd},
      );
      for (final r in attRes.rows) {
        final empId = int.tryParse(r.colByName('employee_id')?.toString() ?? '') ?? 0;
        if (empId <= 0 || result.containsKey(empId)) continue;
        final days = double.tryParse(r.colByName('att_days')?.toString() ?? '') ?? 0.0;
        result[empId] = (
          workDays: days,
          regularPay: 0.0,
          extraPay: 0.0,
          fromPayroll: false,
        );
      }
    } catch (_) {}

    return result;
  }

  Future<Response> _listYearSheets(Request request) async {
    if (!_isAllowedRole(request)) {
      return _json(403, {'status': 'error', 'error': 'HR or admin role required'});
    }
    try {
      final yearRaw = request.url.queryParameters['year']?.trim() ?? '';
      final year = int.tryParse(yearRaw) ?? DateTime.now().year;
      if (year < 2020 || year > 2100) {
        return _json(400, {'status': 'error', 'error': 'Invalid year'});
      }
      final entityParam = request.url.queryParameters['entity'];
      final schema = PayrollCalendarHelper.resolveSchema(
        entity: entityParam,
        yearMonth: '$year-01',
      );
      final conn = await _connectionFactory();
      await _ensureSchemaTables(conn, schema);

      final sheetTable = _table(schema, 'monthly_payroll_sheet');
      final res = await conn.execute(
        '''
        SELECT id, `year_month`, sheet_doc_prefix, employee_count,
               created_source, created_by, created_at, updated_at
        FROM $sheetTable
        WHERE `year_month` LIKE :prefix
        ORDER BY `year_month` ASC
        ''',
        {'prefix': '$year-%'},
      );
      final months = res.rows.map<Map<String, dynamic>>((row) {
        return {
          'id': int.tryParse(row.colByName('id')?.toString() ?? '') ?? 0,
          'year_month': row.colByName('year_month')?.toString() ?? '',
          'sheet_doc_prefix':
              row.colByName('sheet_doc_prefix')?.toString() ?? '',
          'employee_count':
              int.tryParse(row.colByName('employee_count')?.toString() ?? '') ??
                  0,
          'created_source': row.colByName('created_source')?.toString() ?? '',
          'created_by': row.colByName('created_by')?.toString() ?? '',
          'created_at': row.colByName('created_at')?.toString() ?? '',
          'updated_at': row.colByName('updated_at')?.toString() ?? '',
        };
      }).toList();

      return _json(200, {
        'ok': true,
        'year': year,
        'entity': PayrollCalendarHelper.entityNameForSchema(schema),
        'schema_name': schema,
        'months': months,
      });
    } catch (e) {
      return _json(500, {'status': 'error', 'error': e.toString()});
    }
  }

  Future<Response> _getMonthSheet(Request request, String yearMonth) async {
    if (!_isAllowedRole(request)) {
      return _json(403, {'status': 'error', 'error': 'HR or admin role required'});
    }
    final parsed = PayrollCalendarHelper.parseYearMonth(yearMonth);
    if (parsed == null) {
      return _json(400, {
        'status': 'error',
        'error': 'Invalid year_month format (expected YYYY-MM)',
      });
    }
    try {
      final entityParam = request.url.queryParameters['entity'];
      final schema = PayrollCalendarHelper.resolveSchema(
        entity: entityParam,
        yearMonth: yearMonth,
      );
      final conn = await _connectionFactory();
      await _ensureSchemaTables(conn, schema);

      final payload = await _loadMonthPayload(
        conn,
        schema: schema,
        yearMonth: yearMonth,
        year: parsed.year,
        month: parsed.month,
      );
      return _json(200, payload);
    } catch (e) {
      return _json(500, {'status': 'error', 'error': e.toString()});
    }
  }

  Future<Response> _generateMonthSheet(Request request) async {
    if (!_isAllowedRole(request)) {
      return _json(403, {'status': 'error', 'error': 'HR or admin role required'});
    }
    try {
      final raw = await request.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return _json(400, {'status': 'error', 'error': 'Invalid JSON body'});
      }
      final body = Map<String, dynamic>.from(decoded);
      final yearMonth = (body['year_month']?.toString() ?? '').trim();
      final parsed = PayrollCalendarHelper.parseYearMonth(yearMonth);
      if (parsed == null) {
        return _json(400, {
          'status': 'error',
          'error': 'Invalid year_month format (expected YYYY-MM)',
        });
      }

      final entityParam = body['entity']?.toString();
      final schema = PayrollCalendarHelper.resolveSchema(
        entity: entityParam,
        yearMonth: yearMonth,
      );
      final sourceRaw = (body['source']?.toString() ?? 'WEB').trim().toUpperCase();
      final source =
          (sourceRaw == 'POS_DESKTOP' || sourceRaw == 'WEB') ? sourceRaw : 'WEB';
      final forceSync = body['force_sync'] == true;
      final actor = _actorLabel(request, body);

      final conn = await _connectionFactory();
      await _ensureSchemaTables(conn, schema);

      final sheetTable = _table(schema, 'monthly_payroll_sheet');
      final itemTable = _table(schema, 'monthly_payroll_sheet_item');
      final empTable = _table(schema, 'employee_profile');
      final userTable = _table(schema, 'user');
      final hasFullName = await _hasFullNameColumn(conn, schema);

      final weeks =
          PayrollCalendarHelper.computeWeeksForMonth(parsed.year, parsed.month);
      final prefix =
          PayrollCalendarHelper.docPrefixForMonth(parsed.year, parsed.month);
      final beYear = parsed.year + 543;
      final mm = parsed.month.toString().padLeft(2, '0');

      bool created = false;
      bool alreadyExists = false;
      bool synced = false;

      await conn.execute('START TRANSACTION');
      try {
        final existingRes = await conn.execute(
          'SELECT id FROM $sheetTable WHERE `year_month` = :ym FOR UPDATE',
          {'ym': yearMonth},
        );
        int sheetId;
        if (existingRes.rows.isNotEmpty) {
          sheetId = int.parse(
            existingRes.rows.first.colByName('id')!.toString(),
          );
          if (!forceSync) {
            alreadyExists = true;
            await conn.execute('COMMIT');
            final payload = await _loadMonthPayload(
              conn,
              schema: schema,
              yearMonth: yearMonth,
              year: parsed.year,
              month: parsed.month,
            );
            return _json(200, {
              ...payload,
              'created': false,
              'already_exists': true,
              'synced': false,
            });
          }
          synced = true;
        } else {
          final insertRes = await conn.execute(
            '''
            INSERT INTO $sheetTable
              (`year_month`, sheet_doc_prefix, weeks_json, employee_count, created_source, created_by)
            VALUES (:ym, :prefix, :weeksJson, 0, :source, :actor)
            ''',
            {
              'ym': yearMonth,
              'prefix': prefix,
              'weeksJson': jsonEncode(weeks),
              'source': source,
              'actor': actor,
            },
          );
          sheetId = insertRes.lastInsertID.toInt();
          created = true;
        }

        final fullNameSelect =
            hasFullName ? 'e.full_name,' : "'' AS full_name,";
        final empRes = await conn.execute('''
          SELECT e.id, e.employee_code, e.display_name, $fullNameSelect
                 e.id_card, e.position, e.role_type, e.wage_type, e.pay_cycle,
                 e.daily_wage, e.base_salary, e.is_social_security, e.sort_order,
                 u.displayName AS user_display_name
          FROM $empTable e
          LEFT JOIN $userTable u ON u.id = e.user_id
          WHERE e.is_active = 1
          ORDER BY e.sort_order ASC, e.id ASC
        ''');

        int count = 0;
        for (final row in empRes.rows) {
          final empId = int.tryParse(row.colByName('id')?.toString() ?? '') ?? 0;
          if (empId <= 0) continue;
          count++;
          final rawCode = (row.colByName('employee_code')?.toString() ?? '').trim();
          final empCode = rawCode.isNotEmpty
              ? rawCode
              : 'EMP${empId.toString().padLeft(3, '0')}';

          final fullName = (row.colByName('full_name')?.toString() ?? '').trim();
          final displayName =
              (row.colByName('display_name')?.toString() ?? '').trim();
          final userDisplay =
              (row.colByName('user_display_name')?.toString() ?? '').trim();
          final empName = fullName.isNotEmpty
              ? fullName
              : (displayName.isNotEmpty
                  ? displayName
                  : (userDisplay.isNotEmpty ? userDisplay : empCode));

          final idCard = (row.colByName('id_card')?.toString() ?? '').trim();
          final roleType =
              (row.colByName('role_type')?.toString() ?? 'OFFICE').trim();
          final position = PayrollCalendarHelper.defaultPositionForRole(
            roleType,
            row.colByName('position')?.toString() ?? '',
          );

          final rawWageType =
              (row.colByName('wage_type')?.toString() ?? 'DAILY')
                  .trim()
                  .toUpperCase();
          final rawPayCycle =
              (row.colByName('pay_cycle')?.toString() ?? 'WEEKLY')
                  .trim()
                  .toUpperCase();
          final isMonthly =
              rawWageType == 'MONTHLY' || rawPayCycle == 'MONTHLY';
          final wageType = isMonthly ? 'MONTHLY' : 'DAILY';
          final payCycle = isMonthly ? 'MONTHLY' : 'WEEKLY';

          final dailyWage =
              double.tryParse(row.colByName('daily_wage')?.toString() ?? '') ??
                  0.0;
          final baseSalary =
              double.tryParse(row.colByName('base_salary')?.toString() ?? '') ??
                  0.0;
          final rateAmount = isMonthly
              ? (baseSalary > 0 ? baseSalary : dailyWage)
              : (dailyWage > 0 ? dailyWage : 350.0);

          final isSSRaw =
              (row.colByName('is_social_security')?.toString() ?? '1').trim();
          final isSS =
              (isSSRaw == '0' || isSSRaw.toLowerCase() == 'false') ? 0 : 1;
          final sortOrder =
              int.tryParse(row.colByName('sort_order')?.toString() ?? '') ?? 0;

          final docPrefix = isMonthly ? 'MP' : 'WP';
          final cleanCode = empCode.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
          final docNo = '$docPrefix-$beYear-$mm-$cleanCode';

          await conn.execute(
            '''
            INSERT INTO $itemTable (
              sheet_id, employee_id, doc_no, employee_code, employee_name,
              id_card, position, wage_type, pay_cycle, rate_amount,
              is_social_security, sort_order
            ) VALUES (
              :sheetId, :empId, :docNo, :empCode, :empName,
              :idCard, :pos, :wageType, :payCycle, :rate,
              :isSS, :sortOrder
            )
            ON DUPLICATE KEY UPDATE
              doc_no = VALUES(doc_no),
              employee_code = VALUES(employee_code),
              employee_name = VALUES(employee_name),
              id_card = VALUES(id_card),
              position = VALUES(position),
              wage_type = VALUES(wage_type),
              pay_cycle = VALUES(pay_cycle),
              rate_amount = VALUES(rate_amount),
              is_social_security = VALUES(is_social_security),
              sort_order = VALUES(sort_order)
            ''',
            {
              'sheetId': sheetId,
              'empId': empId,
              'docNo': docNo,
              'empCode': empCode,
              'empName': empName,
              'idCard': idCard,
              'pos': position,
              'wageType': wageType,
              'payCycle': payCycle,
              'rate': rateAmount,
              'isSS': isSS,
              'sortOrder': sortOrder,
            },
          );
        }

        await conn.execute(
          '''
          UPDATE $sheetTable
          SET weeks_json = :weeksJson,
              employee_count = :cnt,
              updated_at = NOW()
          WHERE id = :sheetId
          ''',
          {
            'weeksJson': jsonEncode(weeks),
            'cnt': count,
            'sheetId': sheetId,
          },
        );
        await conn.execute('COMMIT');
      } catch (_) {
        try {
          await conn.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }

      final payload = await _loadMonthPayload(
        conn,
        schema: schema,
        yearMonth: yearMonth,
        year: parsed.year,
        month: parsed.month,
      );
      return _json(200, {
        ...payload,
        'created': created,
        'already_exists': alreadyExists,
        'synced': synced,
      });
    } catch (e) {
      return _json(500, {'status': 'error', 'error': e.toString()});
    }
  }

  Future<Response> _saveOrResetSummary(Request request, String yearMonth) async {
    if (!_isAllowedRole(request)) {
      return _json(403, {'status': 'error', 'error': 'HR or admin role required'});
    }
    final parsed = PayrollCalendarHelper.parseYearMonth(yearMonth);
    if (parsed == null) {
      return _json(400, {
        'status': 'error',
        'error': 'Invalid year_month format (expected YYYY-MM)',
      });
    }
    try {
      final raw = await request.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return _json(400, {'status': 'error', 'error': 'Invalid JSON body'});
      }
      final body = Map<String, dynamic>.from(decoded);
      final schema = PayrollCalendarHelper.resolveSchema(
        entity: body['entity']?.toString(),
        yearMonth: yearMonth,
      );
      final resetFromPos = body['reset_from_pos'] == true;

      final conn = await _connectionFactory();
      await _ensureSchemaTables(conn, schema);

      final sheetTable = _table(schema, 'monthly_payroll_sheet');
      final itemTable = _table(schema, 'monthly_payroll_sheet_item');

      final sheetRes = await conn.execute(
        'SELECT id FROM $sheetTable WHERE `year_month` = :ym LIMIT 1',
        {'ym': yearMonth},
      );
      if (sheetRes.rows.isEmpty) {
        return _json(404, {'status': 'error', 'error': 'Monthly sheet not created yet'});
      }
      final sheetId = int.parse(sheetRes.rows.first.colByName('id')!.toString());

      await conn.execute('START TRANSACTION');
      try {
        if (resetFromPos) {
          await conn.execute(
            'UPDATE $itemTable SET is_overridden = 0 WHERE sheet_id = :sheetId',
            {'sheetId': sheetId},
          );
        } else {
          final itemsRaw = body['items'];
          if (itemsRaw is! List) {
            await conn.execute('ROLLBACK');
            return _json(400, {'status': 'error', 'error': 'items list required'});
          }
          for (final entry in itemsRaw) {
            if (entry is! Map) continue;
            final empId = int.tryParse(entry['employee_id']?.toString() ?? '') ?? 0;
            if (empId <= 0) continue;
            final workDays =
                double.tryParse(entry['work_days']?.toString() ?? '') ?? 0.0;
            final regularPay =
                double.tryParse(entry['regular_pay']?.toString() ?? '') ?? 0.0;
            final otOrExtra =
                double.tryParse(entry['ot_or_extra']?.toString() ?? '') ?? 0.0;
            final ssoEmp =
                double.tryParse(entry['sso_employee']?.toString() ?? '') ?? 0.0;
            final ssoEmpr =
                double.tryParse(entry['sso_employer']?.toString() ?? '') ?? ssoEmp;
            final wht =
                double.tryParse(entry['wht_pnd1']?.toString() ?? '') ?? 0.0;
            await conn.execute(
              '''
              UPDATE $itemTable
              SET work_days = :workDays,
                  regular_pay = :regularPay,
                  ot_or_extra = :otOrExtra,
                  sso_employee = :ssoEmp,
                  sso_employer = :ssoEmpr,
                  wht_pnd1 = :wht,
                  is_overridden = 1
              WHERE sheet_id = :sheetId AND employee_id = :empId
              ''',
              {
                'workDays': workDays,
                'regularPay': regularPay,
                'otOrExtra': otOrExtra,
                'ssoEmp': ssoEmp,
                'ssoEmpr': ssoEmpr,
                'wht': wht,
                'sheetId': sheetId,
                'empId': empId,
              },
            );
          }
        }
        await conn.execute(
          'UPDATE $sheetTable SET updated_at = NOW() WHERE id = :sheetId',
          {'sheetId': sheetId},
        );
        await conn.execute('COMMIT');
      } catch (_) {
        try {
          await conn.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }

      final payload = await _loadMonthPayload(
        conn,
        schema: schema,
        yearMonth: yearMonth,
        year: parsed.year,
        month: parsed.month,
      );
      return _json(200, {
        ...payload,
        'saved': !resetFromPos,
        'reset': resetFromPos,
      });
    } catch (e) {
      return _json(500, {'status': 'error', 'error': e.toString()});
    }
  }

  Future<Map<String, dynamic>> _loadMonthPayload(
    dynamic conn, {
    required String schema,
    required String yearMonth,
    required int year,
    required int month,
  }) async {
    final sheetTable = _table(schema, 'monthly_payroll_sheet');
    final itemTable = _table(schema, 'monthly_payroll_sheet_item');
    final empTable = _table(schema, 'employee_profile');

    final defaultWeeks = PayrollCalendarHelper.computeWeeksForMonth(year, month);

    final cntRes = await conn.execute(
      'SELECT COUNT(*) AS cnt FROM $empTable WHERE is_active = 1',
    );
    final activeEmpCount =
        int.tryParse(cntRes.rows.first.colByName('cnt')?.toString() ?? '') ?? 0;

    final sheetRes = await conn.execute(
      '''
      SELECT id, `year_month`, sheet_doc_prefix, weeks_json, employee_count,
             created_source, created_by, created_at, updated_at
      FROM $sheetTable
      WHERE `year_month` = :ym
      LIMIT 1
      ''',
      {'ym': yearMonth},
    );

    if (sheetRes.rows.isEmpty) {
      return {
        'ok': true,
        'exists': false,
        'entity': PayrollCalendarHelper.entityNameForSchema(schema),
        'schema_name': schema,
        'year_month': yearMonth,
        'sso_max_wage': PayrollCalendarHelper.ssoMaxWageBase,
        'sso_max_contribution':
            (PayrollCalendarHelper.ssoMaxWageBase * PayrollCalendarHelper.ssoRate)
                .round(),
        'weeks': defaultWeeks,
        'sheet': null,
        'items': <Map<String, dynamic>>[],
        'active_employee_count': activeEmpCount,
      };
    }

    final sRow = sheetRes.rows.first;
    final sheetId = int.parse(sRow.colByName('id')!.toString());
    List<dynamic> weeks = defaultWeeks;
    try {
      final parsedWeeks =
          jsonDecode(sRow.colByName('weeks_json')?.toString() ?? '[]');
      if (parsedWeeks is List && parsedWeeks.isNotEmpty) {
        weeks = parsedWeeks;
      }
    } catch (_) {}

    final autoMetrics = await _computePosAutoMetrics(
      conn,
      schema: schema,
      year: year,
      month: month,
      weeks: weeks,
    );

    final itemsRes = await conn.execute(
      '''
      SELECT id, employee_id, doc_no, employee_code, employee_name, id_card,
             position, wage_type, pay_cycle, rate_amount, is_social_security,
             sort_order, auto_work_days, work_days, regular_pay, ot_or_extra,
             sso_employee, sso_employer, wht_pnd1, is_overridden
      FROM $itemTable
      WHERE sheet_id = :sheetId
      ORDER BY sort_order ASC, employee_id ASC
      ''',
      {'sheetId': sheetId},
    );

    final items = <Map<String, dynamic>>[];
    for (final r in itemsRes.rows) {
      final itemId = int.tryParse(r.colByName('id')?.toString() ?? '') ?? 0;
      final empId =
          int.tryParse(r.colByName('employee_id')?.toString() ?? '') ?? 0;
      final isSSRaw =
          (r.colByName('is_social_security')?.toString() ?? '1').trim();
      final isSS = isSSRaw != '0' && isSSRaw.toLowerCase() != 'false';
      final wageType = r.colByName('wage_type')?.toString() ?? 'DAILY';
      final payCycle = r.colByName('pay_cycle')?.toString() ?? 'WEEKLY';
      final isMonthly = payCycle == 'MONTHLY' || wageType == 'MONTHLY';
      final rateAmount =
          double.tryParse(r.colByName('rate_amount')?.toString() ?? '') ?? 0.0;
      final isOverRaw =
          (r.colByName('is_overridden')?.toString() ?? '0').trim();
      final isOverridden =
          isOverRaw != '0' && isOverRaw.toLowerCase() != 'false';

      final metric = autoMetrics[empId];
      final double autoDays = metric?.workDays ?? 0.0;
      final double autoRegular = (metric != null && metric.fromPayroll)
          ? metric.regularPay
          : (isMonthly ? rateAmount : (autoDays * rateAmount));
      final double autoExtra = metric?.extraPay ?? 0.0;
      final double autoGross = autoRegular + autoExtra;
      final double autoSso = PayrollCalendarHelper.computeSsoContribution(
        autoGross,
        isSocialSecurity: isSS,
      );

      double workDays;
      double regularPay;
      double otOrExtra;
      double ssoEmp;
      double ssoEmpr;
      double whtPnd1;

      if (isOverridden) {
        workDays =
            double.tryParse(r.colByName('work_days')?.toString() ?? '') ?? 0.0;
        regularPay =
            double.tryParse(r.colByName('regular_pay')?.toString() ?? '') ??
                0.0;
        otOrExtra =
            double.tryParse(r.colByName('ot_or_extra')?.toString() ?? '') ??
                0.0;
        ssoEmp =
            double.tryParse(r.colByName('sso_employee')?.toString() ?? '') ??
                0.0;
        ssoEmpr =
            double.tryParse(r.colByName('sso_employer')?.toString() ?? '') ??
                ssoEmp;
        whtPnd1 =
            double.tryParse(r.colByName('wht_pnd1')?.toString() ?? '') ?? 0.0;
        try {
          await conn.execute(
            'UPDATE $itemTable SET auto_work_days = :autoDays WHERE id = :id',
            {'autoDays': autoDays, 'id': itemId},
          );
        } catch (_) {}
      } else {
        workDays = autoDays;
        regularPay = autoRegular;
        otOrExtra = autoExtra;
        ssoEmp = autoSso;
        ssoEmpr = autoSso;
        whtPnd1 =
            double.tryParse(r.colByName('wht_pnd1')?.toString() ?? '') ?? 0.0;
        try {
          await conn.execute(
            '''
            UPDATE $itemTable
            SET auto_work_days = :autoDays,
                work_days = :workDays,
                regular_pay = :regularPay,
                ot_or_extra = :otOrExtra,
                sso_employee = :ssoEmp,
                sso_employer = :ssoEmpr
            WHERE id = :id AND is_overridden = 0
            ''',
            {
              'autoDays': autoDays,
              'workDays': workDays,
              'regularPay': regularPay,
              'otOrExtra': otOrExtra,
              'ssoEmp': ssoEmp,
              'ssoEmpr': ssoEmpr,
              'id': itemId,
            },
          );
        } catch (_) {}
      }

      final grossPay = regularPay + otOrExtra;
      final netPay = grossPay - ssoEmp - whtPnd1;

      items.add({
        'id': itemId,
        'employee_id': empId,
        'doc_no': r.colByName('doc_no')?.toString() ?? '',
        'employee_code': r.colByName('employee_code')?.toString() ?? '',
        'employee_name': r.colByName('employee_name')?.toString() ?? '',
        'id_card': r.colByName('id_card')?.toString() ?? '',
        'position': r.colByName('position')?.toString() ?? '',
        'wage_type': wageType,
        'pay_cycle': payCycle,
        'rate_amount': rateAmount,
        'is_social_security': isSS,
        'sort_order':
            int.tryParse(r.colByName('sort_order')?.toString() ?? '') ?? 0,
        'auto_work_days': autoDays,
        'work_days': workDays,
        'regular_pay': regularPay,
        'ot_or_extra': otOrExtra,
        'gross_pay': grossPay,
        'sso_employee': ssoEmp,
        'sso_employer': ssoEmpr,
        'wht_pnd1': whtPnd1,
        'net_pay': netPay,
        'is_overridden': isOverridden,
      });
    }

    return {
      'ok': true,
      'exists': true,
      'entity': PayrollCalendarHelper.entityNameForSchema(schema),
      'schema_name': schema,
      'year_month': yearMonth,
      'sso_max_wage': PayrollCalendarHelper.ssoMaxWageBase,
      'sso_max_contribution':
          (PayrollCalendarHelper.ssoMaxWageBase * PayrollCalendarHelper.ssoRate)
              .round(),
      'weeks': weeks,
      'sheet': {
        'id': sheetId,
        'year_month': sRow.colByName('year_month')?.toString() ?? yearMonth,
        'sheet_doc_prefix': sRow.colByName('sheet_doc_prefix')?.toString() ?? '',
        'employee_count':
            int.tryParse(sRow.colByName('employee_count')?.toString() ?? '') ??
                items.length,
        'created_source': sRow.colByName('created_source')?.toString() ?? '',
        'created_by': sRow.colByName('created_by')?.toString() ?? '',
        'created_at': sRow.colByName('created_at')?.toString() ?? '',
        'updated_at': sRow.colByName('updated_at')?.toString() ?? '',
      },
      'items': items,
      'active_employee_count': activeEmpCount,
    };
  }

  Response _json(int statusCode, Map<String, dynamic> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  }
}
