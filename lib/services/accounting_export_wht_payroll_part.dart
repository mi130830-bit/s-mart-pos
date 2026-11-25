part of 'accounting_export_service.dart';

extension _AccountingExportWhtPayroll on AccountingExportService {
  Future<File?> _buildWhtSummaryReport(DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          id,
          title,
          amount,
          category,
          expenseDate,
          note,
          COALESCE(type, 'EXPENSE') as type
        FROM expense
        WHERE expenseDate BETWEEN :start AND :end
          AND (type = 'EXPENSE' OR type IS NULL)
        ORDER BY expenseDate ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['สรุปภาษีหัก ณ ที่จ่าย WHT'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

      final periodLabel = '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
      sheet.appendRow([TextCellValue('รายการรายจ่ายรอตรวจภาษีหัก ณ ที่จ่าย ประจำงวด $periodLabel')]);
      sheet.appendRow([TextCellValue('ยังไม่มีทะเบียนหักภาษีที่ยืนยันแล้ว ไม่ใช่แบบ ภ.ง.ด. หรือหนังสือรับรอง 50 ทวิ')]);

      _writeHeader(sheet, [
        'ลำดับ',
        'วันที่บันทึกรายจ่าย (ต้องตรวจวันจ่ายจริง)',
        'รายการ (ต้องยืนยันผู้รับเงิน)',
        'หมวดหมู่ค่าใช้จ่าย',
        'ประเภทเงินได้พึงประเมิน',
        'จำนวนเงินตามบันทึก (ต้องยืนยันฐานภาษี)',
        'อัตราภาษี (%)',
        'ภาษีหัก ณ ที่จ่าย (บาท)',
        'ยอดจ่ายสุทธิ (บาท)',
        'แบบที่ใช้ยื่น',
        'หมายเหตุ',
      ]);

      double sumBase = 0;
      int idx = 1;

      for (var r in rows) {
        final amount = _toDouble(r['amount']);
        sumBase += amount;

        sheet.appendRow([
          TextCellValue('$idx'),
          TextCellValue(_fmtDate(r['expenseDate'])),
          TextCellValue(r['title']?.toString() ?? ''),
          TextCellValue(r['category']?.toString() ?? ''),
          TextCellValue('รอจำแนกประเภทเงินได้'),
          DoubleCellValue(amount),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('รอตรวจผู้จ่าย/ผู้รับ/ประเภทเงินได้'),
          TextCellValue(r['note']?.toString() ?? ''),
        ]);
        idx++;
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมทั้งสิ้น',
        _nf.format(sumBase), '', 'ยังไม่ยืนยัน', 'ยังไม่ยืนยัน', '', '',
      ]);

      // ✅ ดึงข้อมูลทะเบียนหัก ณ ที่จ่าย (wht_records) ที่ยืนยันแล้วมาใส่เพิ่มอีกชีต
      try {
        final whtRows = await _db.query('''
          SELECT doc_no, form_type, payment_date, payee_name, payee_tax_id,
                 income_description, gross_amount, wht_rate, wht_amount, payer_condition
          FROM wht_records
          WHERE payment_date BETWEEN :start AND :end
          ORDER BY payment_date ASC, id ASC
        ''', {
          'start': DateFormat('yyyy-MM-dd').format(start),
          'end': DateFormat('yyyy-MM-dd').format(end),
        });
        if (whtRows.isNotEmpty) {
          final whtSheet = excel['ทะเบียน 50 ทวิ (ยืนยันแล้ว)'];
          _writeContext(whtSheet, start, end);
          whtSheet.appendRow([TextCellValue('ทะเบียนหักภาษี ณ ที่จ่าย (ยืนยันแล้ว) ประจำงวด $periodLabel')]);
          _writeHeader(whtSheet, [
            'เลขที่ 50 ทวิ',
            'แบบที่ยื่น',
            'วันที่จ่าย',
            'ผู้ถูกหักภาษี',
            'เลข 13 หลัก',
            'ประเภทเงินได้',
            'ยอดเงินได้ (บาท)',
            'อัตรา (%)',
            'ภาษีที่หัก (บาท)',
            'เงื่อนไข',
          ]);
          double sumGross = 0;
          double sumTax = 0;
          for (final w in whtRows) {
            final gross = _toDouble(w['gross_amount']);
            final rate = _toDouble(w['wht_rate']);
            final tax = _toDouble(w['wht_amount']);
            sumGross += gross;
            sumTax += tax;
            whtSheet.appendRow([
              TextCellValue(w['doc_no']?.toString() ?? ''),
              TextCellValue(w['form_type']?.toString() ?? ''),
              TextCellValue(_fmtDate(w['payment_date'])),
              TextCellValue(w['payee_name']?.toString() ?? ''),
              TextCellValue(w['payee_tax_id']?.toString() ?? ''),
              TextCellValue(w['income_description']?.toString() ?? ''),
              DoubleCellValue(gross),
              DoubleCellValue(rate * 100),
              DoubleCellValue(tax),
              TextCellValue(w['payer_condition']?.toString() ?? ''),
            ]);
          }
          _writeSumRow(whtSheet, whtRows.length + 3, [
            '', '', '', '', '', 'รวมทั้งสิ้น',
            _nf.format(sumGross), '', _nf.format(sumTax), '',
          ]);
        }
      } catch (e) {
        debugPrint('ℹ️ [AccountingExport] wht_records optional skip: $e');
      }

      return await _saveExcel(excel, 'tmp_wht_summary');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildWhtSummaryReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 8. ทะเบียนเงินเดือนและประกันสังคม (Monthly Payroll Ledger)
  //    รวมพนักงาน 7 คน + ผู้บริหาร
  //    ส่งประกันสังคมภายในวันที่ 15 และใช้ลงบัญชีค่าแรง
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> _buildPayrollSummaryReport(DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          ep.id,
          COALESCE(ep.employee_code, CONCAT('EMP-', LPAD(ep.id, 3, '0'))) AS empCode,
          COALESCE(ep.display_name, 'พนักงาน') AS empName,
          COALESCE(ep.id_card, '') AS idCard,
          COALESCE(ep.position, 'พนักงานประจำร้าน') AS position,
          pr.baseSalary,
          COALESCE(ep.daily_wage, 0) AS dailyWage,
          COALESCE(ep.is_social_security, 1) AS isSocialSecurity,
          COALESCE(pr.workDays, 0) AS workDays,
          COALESCE(pr.dailyWageTotal, 0) AS dailyWageTotal,
          COALESCE(pr.additionalPay, 0) AS additionalPay,
          pr.prGrossPay,
          pr.prSocialSecurity,
          pr.prAdvance,
          pr.prNetPay,
          COALESCE(pr.status, 'ESTIMATED') AS status
        FROM employee_profile ep
        LEFT JOIN (
          SELECT
            employee_id,
            SUM(COALESCE(base_salary, 0)) AS baseSalary,
            SUM(COALESCE(work_days, 0)) AS workDays,
            SUM(COALESCE(daily_wage_total, 0)) AS dailyWageTotal,
            SUM(COALESCE(overtime_pay, 0) + COALESCE(bonus, 0) + COALESCE(trip_total_fee, 0)) AS additionalPay,
            SUM(gross_pay) AS prGrossPay,
            SUM(social_security) AS prSocialSecurity,
            SUM(advance_deductions) AS prAdvance,
            SUM(net_pay) AS prNetPay,
            MAX(status) AS status
          FROM payroll_record
          WHERE period_end >= :start AND period_end <= :end
          GROUP BY employee_id
        ) pr ON ep.id = pr.employee_id
        WHERE ep.is_active = 1 OR pr.employee_id IS NOT NULL
        ORDER BY ep.sort_order ASC, ep.id ASC
      ''', {
        'start': start.toIso8601String().split('T')[0],
        'end': end.toIso8601String().split('T')[0],
      });

      final excel = Excel.createExcel();
      final sheet = excel['ทะเบียนเงินเดือน (Payroll)'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

      final periodLabel = '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
      sheet.appendRow([TextCellValue('ทะเบียนเงินเดือนและสมทบประกันสังคม ประจำงวด $periodLabel')]);
      sheet.appendRow([TextCellValue('')]);

      _writeHeader(sheet, [
        'ลำดับ',
        'รหัสพนักงาน',
        'ชื่อ-นามสกุล',
        'เลขบัตรประชาชน 13 หลัก',
        'ตำแหน่งงาน',
        'ค่าจ้างพื้นฐาน / เงินเดือน (บาท)',
        'เบี้ยขยัน / OT / ค่าเที่ยว (บาท)',
        'เงินได้รวม (Gross Pay) (บาท)',
        'หักประกันสังคม - ส่วนลูกจ้าง (บาท)',
        'สมทบประกันสังคม - ส่วนนายจ้าง (บาท)',
        'หักเงินเบิกล่วงหน้า (บาท)',
        'เงินได้สุทธิที่จ่ายจริง (Net Pay) (บาท)',
        'สถานะการจ่าย',
      ]);

      double sumBase = 0, sumAdd = 0, sumGross = 0;
      double sumEmployeeSS = 0, sumAdv = 0, sumNet = 0;

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final base = _toDouble(r['baseSalary']);
        final dailyTotal = _toDouble(r['dailyWageTotal']);
        final hasPayroll = r['prGrossPay'] != null;
        final effectiveBase = hasPayroll ? (base > 0 ? base : dailyTotal) : 0.0;
        final addPay = _toDouble(r['additionalPay']);

        final gross = _toDouble(r['prGrossPay']);
        // Preserve recorded zero; never fabricate payroll or contributions.
        final employeeSS = _toDouble(r['prSocialSecurity']);

        final advance = _toDouble(r['prAdvance']);
        final netPay = _toDouble(r['prNetPay']);

        sumBase += effectiveBase;
        sumAdd += addPay;
        sumGross += gross;
        sumEmployeeSS += employeeSS;
        sumAdv += advance;
        sumNet += netPay;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['empCode']?.toString() ?? ''),
          TextCellValue(r['empName']?.toString() ?? ''),
          TextCellValue(r['idCard']?.toString() ?? ''),
          TextCellValue(r['position']?.toString() ?? ''),
          hasPayroll ? DoubleCellValue(effectiveBase) : TextCellValue('ยังไม่มีงวดเงินเดือน'),
          hasPayroll ? DoubleCellValue(addPay) : TextCellValue(''),
          hasPayroll ? DoubleCellValue(gross) : TextCellValue(''),
          r['prSocialSecurity'] == null ? TextCellValue('ยังไม่ยืนยัน') : DoubleCellValue(employeeSS),
          TextCellValue('รอตรวจยอดนำส่งนายจ้าง'),
          r['prAdvance'] == null ? TextCellValue('') : DoubleCellValue(advance),
          r['prNetPay'] == null ? TextCellValue('ยังไม่ยืนยัน') : DoubleCellValue(netPay),
          TextCellValue(r['status']?.toString() ?? 'ยังไม่มีงวดเงินเดือน'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมเฉพาะค่าที่บันทึก (${rows.length} รายการ)',
        _nf.format(sumBase),
        _nf.format(sumAdd),
        _nf.format(sumGross),
        _nf.format(sumEmployeeSS),
        'ยังไม่ยืนยัน',
        _nf.format(sumAdv),
        _nf.format(sumNet),
        '',
      ]);

      return await _saveExcel(excel, 'tmp_payroll_summary');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildPayrollSummaryReport: $e');
      return null;
    }
  }

  // 🛠️ HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void _removeDefaultSheet(Excel excel) {
    try {
      excel.delete('Sheet1');
    } catch (_) {}
  }

  void _writeHeader(Sheet sheet, List<String> columns) {
    sheet.appendRow(columns.map((c) => TextCellValue(c)).toList());
  }

  void _writeContext(Sheet sheet, DateTime start, DateTime end) {
    final settings = SettingsService();
    sheet.appendRow([TextCellValue('เตรียมบัญชีบริษัทจด VAT — ตรวจเอกสารและข้อมูลบริษัทก่อนยื่น')]);
    sheet.appendRow([TextCellValue('บริษัท: ${_company['name']?.isNotEmpty == true ? _company['name'] : 'รอจดทะเบียน/ระบุชื่อ'}'),
      TextCellValue('เลขผู้เสียภาษีบริษัท: ${_company['taxId'] ?? ''}')]);
    sheet.appendRow([TextCellValue('ที่อยู่บริษัท: ${_company['address'] ?? ''}'),
      TextCellValue('สาขา: ${_company['branch'] ?? ''}')]);
    sheet.appendRow([TextCellValue('ช่วงที่เลือก ${_fmtDate(start)} - ${_fmtDate(end)}'),
      TextCellValue('สร้าง ${DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.now())}')]);
    sheet.appendRow([TextCellValue('เริ่มบริษัท: ${_company['companyStart'] ?? 'ยังไม่ระบุ'} / เริ่ม VAT: ${_company['vatStart'] ?? 'ยังไม่ระบุ'} / ร้านต้นทาง POS: ${settings.shopName}')]);
  }

  void _writeSumRow(Sheet sheet, int _, List<String> values) {
    sheet.appendRow(values.map<CellValue>((v) {
      final number = double.tryParse(v.replaceAll(',', ''));
      return number == null ? TextCellValue(v) : DoubleCellValue(number);
    }).toList());
  }

  Future<File?> _saveExcel(Excel excel, String name) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/${name}_${const Uuid().v4()}.xlsx';
    final bytes = excel.save();
    if (bytes == null) return null;
    final file = File(path);
    await file.writeAsBytes(bytes);
    return file;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) {
      final parsed = double.tryParse(v);
      if (parsed != null && parsed.isFinite) return parsed;
      throw FormatException('Invalid recorded number');
    }
    if (v is num) return v.toDouble();
    throw FormatException('Invalid recorded number');
  }

  String _fmtDate(dynamic v) {
    if (v == null) return '';
    try {
      if (v is DateTime) return _dateFmt.format(v);
      return _dateFmt.format(DateTime.parse(v.toString()));
    } catch (_) {
      return v.toString();
    }
  }
}
