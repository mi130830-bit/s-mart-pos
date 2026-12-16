import 'dart:convert';

import '../../services/hr/hr_payroll_rules.dart';
import '../../services/mysql_service.dart';

class MonthlyPayrollWeek {
  const MonthlyPayrollWeek({
    required this.weekNo,
    required this.startDate,
    required this.endDate,
    required this.payDate,
  });

  final int weekNo;
  final String startDate; // YYYY-MM-DD (Monday)
  final String endDate; // YYYY-MM-DD (Saturday)
  final String payDate; // YYYY-MM-DD (Saturday)

  Map<String, dynamic> toJson() => {
        'week_no': weekNo,
        'start_date': startDate,
        'end_date': endDate,
        'pay_date': payDate,
      };

  factory MonthlyPayrollWeek.fromJson(Map<String, dynamic> json) =>
      MonthlyPayrollWeek(
        weekNo: int.tryParse(json['week_no']?.toString() ?? '') ?? 1,
        startDate: json['start_date']?.toString() ?? '',
        endDate: json['end_date']?.toString() ?? '',
        payDate: json['pay_date']?.toString() ?? '',
      );
}

class MonthlyPayrollSheetItem {
  const MonthlyPayrollSheetItem({
    required this.employeeId,
    required this.docNo,
    required this.employeeCode,
    required this.employeeName,
    required this.idCard,
    required this.position,
    required this.wageType,
    required this.payCycle,
    required this.rateAmount,
    required this.isSocialSecurity,
    required this.sortOrder,
    this.autoWorkDays = 0.0,
    this.workDays = 0.0,
    this.regularPay = 0.0,
    this.otOrExtra = 0.0,
    this.ssoEmployee = 0.0,
    this.ssoEmployer = 0.0,
    this.whtPnd1 = 0.0,
    this.isOverridden = false,
  });

  final int employeeId;
  final String docNo;
  final String employeeCode;
  final String employeeName;
  final String idCard;
  final String position;
  final String wageType; // DAILY | MONTHLY
  final String payCycle; // WEEKLY | MONTHLY
  final double rateAmount;
  final bool isSocialSecurity;
  final int sortOrder;
  final double autoWorkDays;
  final double workDays;
  final double regularPay;
  final double otOrExtra;
  final double ssoEmployee;
  final double ssoEmployer;
  final double whtPnd1;
  final bool isOverridden;

  bool get isMonthly => payCycle == 'MONTHLY' || wageType == 'MONTHLY';
  double get grossPay => regularPay + otOrExtra;
  double get netPay => grossPay - ssoEmployee - whtPnd1;

  MonthlyPayrollSheetItem copyWith({
    double? autoWorkDays,
    double? workDays,
    double? regularPay,
    double? otOrExtra,
    double? ssoEmployee,
    double? ssoEmployer,
    double? whtPnd1,
    bool? isOverridden,
  }) =>
      MonthlyPayrollSheetItem(
        employeeId: employeeId,
        docNo: docNo,
        employeeCode: employeeCode,
        employeeName: employeeName,
        idCard: idCard,
        position: position,
        wageType: wageType,
        payCycle: payCycle,
        rateAmount: rateAmount,
        isSocialSecurity: isSocialSecurity,
        sortOrder: sortOrder,
        autoWorkDays: autoWorkDays ?? this.autoWorkDays,
        workDays: workDays ?? this.workDays,
        regularPay: regularPay ?? this.regularPay,
        otOrExtra: otOrExtra ?? this.otOrExtra,
        ssoEmployee: ssoEmployee ?? this.ssoEmployee,
        ssoEmployer: ssoEmployer ?? this.ssoEmployer,
        whtPnd1: whtPnd1 ?? this.whtPnd1,
        isOverridden: isOverridden ?? this.isOverridden,
      );
}

class MonthlyPayrollSheetHeader {
  const MonthlyPayrollSheetHeader({
    required this.id,
    required this.yearMonth,
    required this.docPrefix,
    required this.employeeCount,
    required this.createdSource,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String yearMonth;
  final String docPrefix;
  final int employeeCount;
  final String createdSource;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
}

class MonthlyPayrollSheetState {
  const MonthlyPayrollSheetState({
    required this.exists,
    required this.schemaName,
    required this.yearMonth,
    required this.weeks,
    required this.activeEmployeeCount,
    this.header,
    this.items = const [],
  });

  final bool exists;
  final String schemaName;
  final String yearMonth;
  final List<MonthlyPayrollWeek> weeks;
  final int activeEmployeeCount;
  final MonthlyPayrollSheetHeader? header;
  final List<MonthlyPayrollSheetItem> items;
}

/// Shared MySQL repository for monthly payroll sheets and auto-pulled/editable
/// monthly summary totals synced 100% between Web and POS Desktop.
class MonthlyPayrollSheetRepository {
  MonthlyPayrollSheetRepository({MySQLService? db})
      : _db = db ?? MySQLService();

  final MySQLService _db;

  static const Set<String> allowedSchemas = {
    'sorborikan',
    'sorborikan_company',
  };

  static final Set<String> _ensuredSchemas = <String>{};
  static final Map<String, bool> _fullNameColumnCache = <String, bool>{};

  static String defaultSchemaForYear(int year) =>
      year >= 2027 ? 'sorborikan_company' : 'sorborikan';

  static String validateSchema(String schema) {
    final normalized = schema.trim();
    if (!allowedSchemas.contains(normalized)) {
      throw ArgumentError('Unsupported schema: $schema');
    }
    return normalized;
  }

  /// Computes every Monday–Saturday week whose Saturday falls inside [year]-[month].
  static List<MonthlyPayrollWeek> computeWeeksForMonth(int year, int month) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final weeks = <MonthlyPayrollWeek>[];
    int weekNo = 0;
    for (int day = 1; day <= lastDay; day++) {
      final sat = DateTime(year, month, day);
      if (sat.weekday == DateTime.saturday) {
        weekNo++;
        final mon = sat.subtract(const Duration(days: 5));
        weeks.add(
          MonthlyPayrollWeek(
            weekNo: weekNo,
            startDate: _fmtIso(mon),
            endDate: _fmtIso(sat),
            payDate: _fmtIso(sat),
          ),
        );
      }
    }
    return weeks;
  }

  static String _fmtIso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _defaultPosition(String roleType, String currentPos) {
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

  Future<void> _ensureConnected() async {
    if (!_db.isConnected()) {
      await _db.connect();
    }
  }

  Future<void> _ensureItemColumn(
    String schema,
    String col,
    String definition,
  ) async {
    final rows = await _db.query(
      '''
      SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
      WHERE TABLE_SCHEMA = :schema
        AND TABLE_NAME = 'monthly_payroll_sheet_item'
        AND COLUMN_NAME = :col
      ''',
      {'schema': schema, 'col': col},
    );
    if (rows.isNotEmpty && (rows.first['cnt']?.toString() ?? '0') != '0') {
      return;
    }
    await _db.execute(
      'ALTER TABLE `$schema`.`monthly_payroll_sheet_item` ADD COLUMN `$col` $definition',
    );
  }

  Future<void> ensureTables(String schema) async {
    final s = validateSchema(schema);
    await _ensureConnected();
    if (_ensuredSchemas.contains(s)) return;

    await _db.execute('''
      CREATE TABLE IF NOT EXISTS `$s`.`monthly_payroll_sheet` (
        id INT AUTO_INCREMENT PRIMARY KEY,
        `year_month` CHAR(7) NOT NULL,
        sheet_doc_prefix VARCHAR(32) NOT NULL,
        weeks_json TEXT NOT NULL,
        employee_count INT NOT NULL DEFAULT 0,
        created_source VARCHAR(20) NOT NULL DEFAULT 'POS_DESKTOP',
        created_by VARCHAR(100) NULL,
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        UNIQUE KEY uq_monthly_payroll_sheet_ym (`year_month`)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');
    await _db.execute('''
      CREATE TABLE IF NOT EXISTS `$s`.`monthly_payroll_sheet_item` (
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
        s, 'auto_work_days', 'DECIMAL(6,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'work_days', 'DECIMAL(6,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'regular_pay', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'ot_or_extra', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'sso_employee', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'sso_employer', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'wht_pnd1', 'DECIMAL(12,2) NOT NULL DEFAULT 0.00');
    await _ensureItemColumn(
        s, 'is_overridden', 'TINYINT(1) NOT NULL DEFAULT 0');

    _ensuredSchemas.add(s);
  }

  Future<bool> _hasFullNameColumn(String schema) async {
    final s = validateSchema(schema);
    if (_fullNameColumnCache.containsKey(s)) return _fullNameColumnCache[s]!;
    try {
      final rows = await _db.query(
        '''
        SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = :schema
          AND TABLE_NAME = 'employee_profile'
          AND COLUMN_NAME = 'full_name'
        ''',
        {'schema': s},
      );
      final exists =
          (rows.isNotEmpty && (rows.first['cnt']?.toString() ?? '0') != '0');
      _fullNameColumnCache[s] = exists;
      return exists;
    } catch (_) {
      return false;
    }
  }

  Future<
      Map<
          int,
          ({
            double workDays,
            double regularPay,
            double extraPay,
            bool fromPayroll
          })>> _computePosAutoMetrics(
    String schema,
    int year,
    int month,
    List<MonthlyPayrollWeek> weeks,
  ) async {
    final mm = month.toString().padLeft(2, '0');
    final lastDay = DateTime(year, month + 1, 0).day;
    final monthStart = '$year-$mm-01';
    final monthEnd = '$year-$mm-${lastDay.toString().padLeft(2, '0')}';
    final attStart = weeks.isNotEmpty ? weeks.first.startDate : monthStart;
    final attEnd = weeks.isNotEmpty ? weeks.last.endDate : monthEnd;

    final result = <int,
        ({
          double workDays,
          double regularPay,
          double extraPay,
          bool fromPayroll
        })>{};

    try {
      final prRows = await _db.query(
        '''
        SELECT employee_id,
               SUM(COALESCE(work_days, 0)) AS w_days,
               SUM(COALESCE(daily_wage_total, 0) + COALESCE(base_salary, 0)) AS reg_pay,
               SUM(COALESCE(overtime_pay, 0) + COALESCE(bonus, 0) + COALESCE(trip_total_fee, 0)) AS extra_pay
        FROM `$schema`.`payroll_record`
        WHERE period_end >= :mStart AND period_end <= :mEnd
        GROUP BY employee_id
        ''',
        {'mStart': monthStart, 'mEnd': monthEnd},
      );
      for (final r in prRows) {
        final empId = int.tryParse(r['employee_id']?.toString() ?? '') ?? 0;
        if (empId <= 0) continue;
        result[empId] = (
          workDays: double.tryParse(r['w_days']?.toString() ?? '') ?? 0.0,
          regularPay: double.tryParse(r['reg_pay']?.toString() ?? '') ?? 0.0,
          extraPay: double.tryParse(r['extra_pay']?.toString() ?? '') ?? 0.0,
          fromPayroll: true,
        );
      }
    } catch (_) {}

    try {
      final attRows = await _db.query(
        '''
        SELECT employee_id, COUNT(DISTINCT `date`) AS att_days
        FROM `$schema`.`attendance_log`
        WHERE clock_in IS NOT NULL
          AND COALESCE(status, '') != 'ABSENT'
          AND `date` >= :attStart AND `date` <= :attEnd
        GROUP BY employee_id
        ''',
        {'attStart': attStart, 'attEnd': attEnd},
      );
      for (final r in attRows) {
        final empId = int.tryParse(r['employee_id']?.toString() ?? '') ?? 0;
        if (empId <= 0 || result.containsKey(empId)) continue;
        result[empId] = (
          workDays: double.tryParse(r['att_days']?.toString() ?? '') ?? 0.0,
          regularPay: 0.0,
          extraPay: 0.0,
          fromPayroll: false,
        );
      }
    } catch (_) {}

    return result;
  }

  Future<Map<String, MonthlyPayrollSheetHeader>> listYearStatuses(
    int year, {
    required String schema,
  }) async {
    final s = validateSchema(schema);
    await ensureTables(s);
    final rows = await _db.query(
      '''
      SELECT id, `year_month`, sheet_doc_prefix, employee_count,
             created_source, created_by, created_at, updated_at
      FROM `$s`.`monthly_payroll_sheet`
      WHERE `year_month` LIKE :prefix
      ORDER BY `year_month` ASC
      ''',
      {'prefix': '$year-%'},
    );
    final map = <String, MonthlyPayrollSheetHeader>{};
    for (final r in rows) {
      final ym = r['year_month']?.toString() ?? '';
      if (ym.isEmpty) continue;
      map[ym] = MonthlyPayrollSheetHeader(
        id: int.tryParse(r['id']?.toString() ?? '') ?? 0,
        yearMonth: ym,
        docPrefix: r['sheet_doc_prefix']?.toString() ?? '',
        employeeCount:
            int.tryParse(r['employee_count']?.toString() ?? '') ?? 0,
        createdSource: r['created_source']?.toString() ?? '',
        createdBy: r['created_by']?.toString() ?? '',
        createdAt: r['created_at']?.toString() ?? '',
        updatedAt: r['updated_at']?.toString() ?? '',
      );
    }
    return map;
  }

  Future<MonthlyPayrollSheetState> getMonthStatus(
    int year,
    int month, {
    required String schema,
  }) async {
    final s = validateSchema(schema);
    await ensureTables(s);
    final ym = '$year-${month.toString().padLeft(2, '0')}';
    final defaultWeeks = computeWeeksForMonth(year, month);

    final cntRows = await _db.query(
      'SELECT COUNT(*) AS cnt FROM `$s`.`employee_profile` WHERE is_active = 1',
    );
    final activeCount = cntRows.isEmpty
        ? 0
        : (int.tryParse(cntRows.first['cnt']?.toString() ?? '') ?? 0);

    final sheetRows = await _db.query(
      '''
      SELECT id, `year_month`, sheet_doc_prefix, weeks_json, employee_count,
             created_source, created_by, created_at, updated_at
      FROM `$s`.`monthly_payroll_sheet`
      WHERE `year_month` = :ym
      LIMIT 1
      ''',
      {'ym': ym},
    );

    if (sheetRows.isEmpty) {
      return MonthlyPayrollSheetState(
        exists: false,
        schemaName: s,
        yearMonth: ym,
        weeks: defaultWeeks,
        activeEmployeeCount: activeCount,
      );
    }

    final row = sheetRows.first;
    final sheetId = int.tryParse(row['id']?.toString() ?? '') ?? 0;
    List<MonthlyPayrollWeek> weeks = defaultWeeks;
    try {
      final decoded = jsonDecode(row['weeks_json']?.toString() ?? '[]');
      if (decoded is List && decoded.isNotEmpty) {
        weeks = decoded
            .whereType<Map>()
            .map((e) => MonthlyPayrollWeek.fromJson(
                  Map<String, dynamic>.from(e),
                ))
            .toList();
      }
    } catch (_) {}

    final autoMetrics = await _computePosAutoMetrics(s, year, month, weeks);

    final itemRows = await _db.query(
      '''
      SELECT id, employee_id, doc_no, employee_code, employee_name, id_card,
             position, wage_type, pay_cycle, rate_amount, is_social_security,
             sort_order, auto_work_days, work_days, regular_pay, ot_or_extra,
             sso_employee, sso_employer, wht_pnd1, is_overridden
      FROM `$s`.`monthly_payroll_sheet_item`
      WHERE sheet_id = :sid
      ORDER BY sort_order ASC, employee_id ASC
      ''',
      {'sid': sheetId},
    );

    final items = <MonthlyPayrollSheetItem>[];
    for (final r in itemRows) {
      final itemId = int.tryParse(r['id']?.toString() ?? '') ?? 0;
      final empId = int.tryParse(r['employee_id']?.toString() ?? '') ?? 0;
      final ssRaw = (r['is_social_security']?.toString() ?? '1').trim();
      final isSS = ssRaw != '0' && ssRaw.toLowerCase() != 'false';
      final wageType = r['wage_type']?.toString() ?? 'DAILY';
      final payCycle = r['pay_cycle']?.toString() ?? 'WEEKLY';
      final isMonthly = payCycle == 'MONTHLY' || wageType == 'MONTHLY';
      final rateAmount =
          double.tryParse(r['rate_amount']?.toString() ?? '') ?? 0.0;
      final overRaw = (r['is_overridden']?.toString() ?? '0').trim();
      final isOverridden = overRaw != '0' && overRaw.toLowerCase() != 'false';

      final metric = autoMetrics[empId];
      final double autoDays = metric?.workDays ?? 0.0;
      final double autoReg = (metric != null && metric.fromPayroll)
          ? metric.regularPay
          : (isMonthly ? rateAmount : (autoDays * rateAmount));
      final double autoOt = metric?.extraPay ?? 0.0;
      final double autoSso = HrPayrollRules.computeSocialSecurityContribution(
        autoReg + autoOt,
        isSocialSecurity: isSS,
      );

      double workDays;
      double regularPay;
      double otOrExtra;
      double ssoEmp;
      double ssoEmpr;
      double whtPnd1;

      if (isOverridden) {
        workDays = double.tryParse(r['work_days']?.toString() ?? '') ?? 0.0;
        regularPay = double.tryParse(r['regular_pay']?.toString() ?? '') ?? 0.0;
        otOrExtra = double.tryParse(r['ot_or_extra']?.toString() ?? '') ?? 0.0;
        ssoEmp = double.tryParse(r['sso_employee']?.toString() ?? '') ?? 0.0;
        ssoEmpr = double.tryParse(r['sso_employer']?.toString() ?? '') ?? ssoEmp;
        whtPnd1 = double.tryParse(r['wht_pnd1']?.toString() ?? '') ?? 0.0;
        try {
          await _db.execute(
            'UPDATE `$s`.`monthly_payroll_sheet_item` SET auto_work_days = :ad WHERE id = :id',
            {'ad': autoDays, 'id': itemId},
          );
        } catch (_) {}
      } else {
        workDays = autoDays;
        regularPay = autoReg;
        otOrExtra = autoOt;
        ssoEmp = autoSso;
        ssoEmpr = autoSso;
        whtPnd1 = double.tryParse(r['wht_pnd1']?.toString() ?? '') ?? 0.0;
        try {
          await _db.execute(
            '''
            UPDATE `$s`.`monthly_payroll_sheet_item`
            SET auto_work_days = :ad,
                work_days = :wd,
                regular_pay = :rp,
                ot_or_extra = :ot,
                sso_employee = :se,
                sso_employer = :sr
            WHERE id = :id AND is_overridden = 0
            ''',
            {
              'ad': autoDays,
              'wd': workDays,
              'rp': regularPay,
              'ot': otOrExtra,
              'se': ssoEmp,
              'sr': ssoEmpr,
              'id': itemId,
            },
          );
        } catch (_) {}
      }

      items.add(
        MonthlyPayrollSheetItem(
          employeeId: empId,
          docNo: r['doc_no']?.toString() ?? '',
          employeeCode: r['employee_code']?.toString() ?? '',
          employeeName: r['employee_name']?.toString() ?? '',
          idCard: r['id_card']?.toString() ?? '',
          position: r['position']?.toString() ?? '',
          wageType: wageType,
          payCycle: payCycle,
          rateAmount: rateAmount,
          isSocialSecurity: isSS,
          sortOrder: int.tryParse(r['sort_order']?.toString() ?? '') ?? 0,
          autoWorkDays: autoDays,
          workDays: workDays,
          regularPay: regularPay,
          otOrExtra: otOrExtra,
          ssoEmployee: ssoEmp,
          ssoEmployer: ssoEmpr,
          whtPnd1: whtPnd1,
          isOverridden: isOverridden,
        ),
      );
    }

    return MonthlyPayrollSheetState(
      exists: true,
      schemaName: s,
      yearMonth: ym,
      weeks: weeks,
      activeEmployeeCount: activeCount,
      header: MonthlyPayrollSheetHeader(
        id: sheetId,
        yearMonth: ym,
        docPrefix: row['sheet_doc_prefix']?.toString() ?? '',
        employeeCount:
            int.tryParse(row['employee_count']?.toString() ?? '') ??
                items.length,
        createdSource: row['created_source']?.toString() ?? '',
        createdBy: row['created_by']?.toString() ?? '',
        createdAt: row['created_at']?.toString() ?? '',
        updatedAt: row['updated_at']?.toString() ?? '',
      ),
      items: items,
    );
  }

  Future<MonthlyPayrollSheetState> saveSummaryOverrides(
    int year,
    int month, {
    required String schema,
    required List<MonthlyPayrollSheetItem> items,
  }) async {
    final s = validateSchema(schema);
    await ensureTables(s);
    final ym = '$year-${month.toString().padLeft(2, '0')}';

    await _db.runExclusiveTransaction(() async {
      await _db.execute('START TRANSACTION');
      try {
        final existing = await _db.query(
          'SELECT id FROM `$s`.`monthly_payroll_sheet` WHERE `year_month` = :ym FOR UPDATE',
          {'ym': ym},
        );
        if (existing.isEmpty) {
          await _db.execute('COMMIT');
          return;
        }
        final sheetId = int.parse(existing.first['id'].toString());
        for (final it in items) {
          await _db.execute(
            '''
            UPDATE `$s`.`monthly_payroll_sheet_item`
            SET work_days = :wd,
                regular_pay = :rp,
                ot_or_extra = :ot,
                sso_employee = :se,
                sso_employer = :sr,
                wht_pnd1 = :wht,
                is_overridden = 1
            WHERE sheet_id = :sid AND employee_id = :empId
            ''',
            {
              'wd': it.workDays,
              'rp': it.regularPay,
              'ot': it.otOrExtra,
              'se': it.ssoEmployee,
              'sr': it.ssoEmployer,
              'wht': it.whtPnd1,
              'sid': sheetId,
              'empId': it.employeeId,
            },
          );
        }
        await _db.execute(
          'UPDATE `$s`.`monthly_payroll_sheet` SET updated_at = NOW() WHERE id = :sid',
          {'sid': sheetId},
        );
        await _db.execute('COMMIT');
      } catch (_) {
        try {
          await _db.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });

    return getMonthStatus(year, month, schema: s);
  }

  Future<MonthlyPayrollSheetState> resetSummaryFromPos(
    int year,
    int month, {
    required String schema,
  }) async {
    final s = validateSchema(schema);
    await ensureTables(s);
    final ym = '$year-${month.toString().padLeft(2, '0')}';

    final existing = await _db.query(
      'SELECT id FROM `$s`.`monthly_payroll_sheet` WHERE `year_month` = :ym LIMIT 1',
      {'ym': ym},
    );
    if (existing.isNotEmpty) {
      final sheetId = int.parse(existing.first['id'].toString());
      await _db.execute(
        'UPDATE `$s`.`monthly_payroll_sheet_item` SET is_overridden = 0 WHERE sheet_id = :sid',
        {'sid': sheetId},
      );
      await _db.execute(
        'UPDATE `$s`.`monthly_payroll_sheet` SET updated_at = NOW() WHERE id = :sid',
        {'sid': sheetId},
      );
    }
    return getMonthStatus(year, month, schema: s);
  }

  Future<MonthlyPayrollSheetState> generateOrSyncMonth(
    int year,
    int month, {
    required String schema,
    String createdBy = 'POS Desktop',
    bool forceSync = false,
  }) async {
    final s = validateSchema(schema);
    await ensureTables(s);
    final ym = '$year-${month.toString().padLeft(2, '0')}';
    final beYear = year + 543;
    final mm = month.toString().padLeft(2, '0');
    final prefix = 'WP-$beYear-$mm';
    final weeks = computeWeeksForMonth(year, month);
    final weeksJson = jsonEncode(weeks.map((w) => w.toJson()).toList());
    final hasFullName = await _hasFullNameColumn(s);

    await _db.runExclusiveTransaction(() async {
      await _db.execute('START TRANSACTION');
      try {
        final existing = await _db.query(
          'SELECT id FROM `$s`.`monthly_payroll_sheet` WHERE `year_month` = :ym FOR UPDATE',
          {'ym': ym},
        );
        int sheetId;
        if (existing.isNotEmpty) {
          sheetId = int.parse(existing.first['id'].toString());
          if (!forceSync) {
            await _db.execute('COMMIT');
            return;
          }
        } else {
          final insertRes = await _db.execute(
            '''
            INSERT INTO `$s`.`monthly_payroll_sheet`
              (`year_month`, sheet_doc_prefix, weeks_json, employee_count, created_source, created_by)
            VALUES (:ym, :prefix, :weeksJson, 0, 'POS_DESKTOP', :createdBy)
            ''',
            {
              'ym': ym,
              'prefix': prefix,
              'weeksJson': weeksJson,
              'createdBy': createdBy,
            },
          );
          sheetId = insertRes.lastInsertID.toInt();
        }

        final fullNameCol =
            hasFullName ? 'e.full_name,' : "'' AS full_name,";
        final empRows = await _db.query('''
          SELECT e.id, e.employee_code, e.display_name, $fullNameCol
                 e.id_card, e.position, e.role_type, e.wage_type, e.pay_cycle,
                 e.daily_wage, e.base_salary, e.is_social_security, e.sort_order,
                 u.displayName AS user_display_name
          FROM `$s`.`employee_profile` e
          LEFT JOIN `$s`.`user` u ON u.id = e.user_id
          WHERE e.is_active = 1
          ORDER BY e.sort_order ASC, e.id ASC
        ''');

        int count = 0;
        for (final r in empRows) {
          final empId = int.tryParse(r['id']?.toString() ?? '') ?? 0;
          if (empId <= 0) continue;
          count++;

          final rawCode = (r['employee_code']?.toString() ?? '').trim();
          final empCode = rawCode.isNotEmpty
              ? rawCode
              : 'EMP${empId.toString().padLeft(3, '0')}';

          final fullName = (r['full_name']?.toString() ?? '').trim();
          final displayName = (r['display_name']?.toString() ?? '').trim();
          final userDisplay =
              (r['user_display_name']?.toString() ?? '').trim();
          final empName = fullName.isNotEmpty
              ? fullName
              : (displayName.isNotEmpty
                  ? displayName
                  : (userDisplay.isNotEmpty ? userDisplay : empCode));

          final idCard = (r['id_card']?.toString() ?? '').trim();
          final roleType = (r['role_type']?.toString() ?? 'OFFICE').trim();
          final position = _defaultPosition(
            roleType,
            r['position']?.toString() ?? '',
          );

          final rawWage =
              (r['wage_type']?.toString() ?? 'DAILY').trim().toUpperCase();
          final rawCycle =
              (r['pay_cycle']?.toString() ?? 'WEEKLY').trim().toUpperCase();
          final isMonthly = rawWage == 'MONTHLY' || rawCycle == 'MONTHLY';
          final wageType = isMonthly ? 'MONTHLY' : 'DAILY';
          final payCycle = isMonthly ? 'MONTHLY' : 'WEEKLY';

          final dailyWage =
              double.tryParse(r['daily_wage']?.toString() ?? '') ?? 0.0;
          final baseSalary =
              double.tryParse(r['base_salary']?.toString() ?? '') ?? 0.0;
          final rate = isMonthly
              ? (baseSalary > 0 ? baseSalary : dailyWage)
              : (dailyWage > 0 ? dailyWage : 350.0);

          final ssRaw = (r['is_social_security']?.toString() ?? '1').trim();
          final isSS = (ssRaw == '0' || ssRaw.toLowerCase() == 'false') ? 0 : 1;
          final sortOrder =
              int.tryParse(r['sort_order']?.toString() ?? '') ?? 0;

          final docPrefix = isMonthly ? 'MP' : 'WP';
          final cleanCode = empCode.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
          final docNo = '$docPrefix-$beYear-$mm-$cleanCode';

          await _db.execute(
            '''
            INSERT INTO `$s`.`monthly_payroll_sheet_item` (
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
              'rate': rate,
              'isSS': isSS,
              'sortOrder': sortOrder,
            },
          );
        }

        await _db.execute(
          '''
          UPDATE `$s`.`monthly_payroll_sheet`
          SET weeks_json = :weeksJson,
              employee_count = :cnt,
              updated_at = NOW()
          WHERE id = :sheetId
          ''',
          {
            'weeksJson': weeksJson,
            'cnt': count,
            'sheetId': sheetId,
          },
        );
        await _db.execute('COMMIT');
      } catch (_) {
        try {
          await _db.execute('ROLLBACK');
        } catch (_) {}
        rethrow;
      }
    });

    return getMonthStatus(year, month, schema: s);
  }
}
