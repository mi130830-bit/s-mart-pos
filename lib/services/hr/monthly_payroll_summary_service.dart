import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import '../../models/hr/monthly_social_security_record.dart';
import '../../repositories/hr/employee_repository.dart';
import '../../repositories/hr/attendance_repository.dart';
import '../../repositories/hr/leave_repository.dart';
import '../logger_service.dart';

class MonthlyPayrollSummaryService {
  final EmployeeRepository _employeeRepo = EmployeeRepository();
  final AttendanceRepository _attendanceRepo = AttendanceRepository();
  final LeaveRepository _leaveRepo = LeaveRepository();

  /// คำนวณสรุปยอดเงินเดือนและเงินสมทบประกันสังคม ประจำเดือน (วันที่ 1 ถึงสิ้นเดือน)
  Future<List<MonthlySocialSecurityRecord>> calculateMonthlySocialSecurity(
      DateTime month) async {
    final startOfMonth = DateTime(month.year, month.month, 1);
    final endOfMonth = DateTime(month.year, month.month + 1, 0);

    final employees = await _employeeRepo.getAll(activeOnly: true);
    final List<MonthlySocialSecurityRecord> list = [];

    for (final emp in employees) {
      // 1. คำนวณวันทำงานจริง (นับเฉพาะวันทำงานที่มีการลงเวลาเข้างาน ไม่รวมวันหยุดพิเศษ)
      final workDays = await _attendanceRepo.countWorkDays(
          emp.id, startOfMonth, endOfMonth);

      // 2. คำนวณวันลาที่ได้รับอนุมัติ
      final leaves = await _leaveRepo.getApprovedInRange(
          emp.id, startOfMonth, endOfMonth);
      double leaveDays = 0.0;
      for (final l in leaves) {
        leaveDays += l.totalDays;
      }

      // 3. คำนวณค่าจ้างรวมทั้งเดือน (Gross Wage)
      double grossWage = 0.0;
      if (emp.wageType == 'DAILY') {
        grossWage = (workDays + leaveDays) * emp.dailyWage;
      } else {
        // MONTHLY (รายเดือน)
        grossWage = emp.baseSalary;
      }

      // 4. คำนวณเงินสมทบประกันสังคม (5% สูงสุด 750 บาท ตามเพดาน 15,000 บาท เฉพาะผู้ที่อยู่ในระบบประกันสังคม)
      double employeeSS = 0.0;
      if (emp.isSocialSecurity && grossWage > 0) {
        final cappedWage = grossWage > 15000.0 ? 15000.0 : grossWage;
        final calculated = (cappedWage * 0.05).roundToDouble();
        employeeSS = calculated > 750.0 ? 750.0 : calculated;
      }
      final employerSS = employeeSS;
      final totalSS = employeeSS + employerSS;

      list.add(
        MonthlySocialSecurityRecord(
          employeeId: emp.id,
          displayName: emp.displayName ?? 'พนักงาน (ID: ${emp.id})',
          idCard: emp.idCard,
          roleType: emp.roleType,
          wageType: emp.wageType,
          dailyWage: emp.dailyWage,
          baseSalary: emp.baseSalary,
          workDays: workDays,
          leaveDays: leaveDays,
          grossWage: grossWage,
          employeeSocialSecurity: employeeSS,
          employerSocialSecurity: employerSS,
          totalSocialSecurity: totalSS,
          isSocialSecurity: emp.isSocialSecurity,
        ),
      );
    }

    return list;
  }

  /// ส่งออกรายงานสรุปประกันสังคมและเงินเดือนเป็น Excel (.xlsx) และเปิดไฟล์อัตโนมัติ
  Future<String?> exportToExcel(
    DateTime month,
    List<MonthlySocialSecurityRecord> records,
  ) async {
    try {
      if (records.isEmpty) {
        debugPrint('⚠️ [MonthlyPayrollSummary] No records to export.');
        return null;
      }

      final excel = Excel.createExcel();
      const sheetName = 'สรุปประกันสังคม สปส.1-10';
      final Sheet sheet = excel[sheetName];
      excel.delete('Sheet1');

      final monthThai = _getThaiMonthYear(month);

      // ── หัวกระดาษเอกสาร ──────────────────────────────
      final titleCell = sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0));
      titleCell.value = TextCellValue(
          'รายงานสรุปค่าจ้างและเงินสมทบประกันสังคม (สปส. 1-10)');
      titleCell.cellStyle = CellStyle(
        bold: true,
        fontSize: 16,
        fontColorHex: ExcelColor.fromHexString('#1E3A5F'),
      );

      final periodCell = sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1));
      final lastDay = DateTime(month.year, month.month + 1, 0).day;
      periodCell.value = TextCellValue(
          'รอบเดือน: $monthThai (1 - $lastDay ${DateFormat('MMMM yyyy', 'th').format(month)}) | ร้าน ส.บริการ ท่าข้าม');
      periodCell.cellStyle = CellStyle(
        bold: true,
        fontSize: 12,
        fontColorHex: ExcelColor.fromHexString('#333333'),
      );

      final printDateCell = sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2));
      printDateCell.value = TextCellValue(
          'วันที่ออกรายงาน: ${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}');
      printDateCell.cellStyle =
          CellStyle(fontColorHex: ExcelColor.fromHexString('#777777'));

      // ── ตารางหัวคอลัมน์ ──────────────────────────────
      final headers = [
        'ลำดับ',
        'เลขประจำตัวประชาชน (13 หลัก)',
        'ชื่อ - สกุล พนักงาน',
        'ประเภทค่าจ้าง',
        'อัตราค่าจ้าง',
        'วันทำงานจริง (วัน)',
        'วันลา (วัน)',
        'ยอดค่าจ้างรวมทั้งเดือน (฿)',
        'เงินสมทบลูกจ้าง 5% (฿)',
        'เงินสมทบนายจ้าง 5% (฿)',
        'รวมเงินนำส่ง สปส. (฿)',
      ];

      const int headerRowIndex = 4;
      for (int i = 0; i < headers.length; i++) {
        final cell = sheet.cell(
            CellIndex.indexByColumnRow(columnIndex: i, rowIndex: headerRowIndex));
        cell.value = TextCellValue(headers[i]);
        cell.cellStyle = CellStyle(
          bold: true,
          backgroundColorHex: ExcelColor.fromHexString('#1E3A5F'),
          fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        );
      }

      // ── แถวข้อมูลพนักงาน ──────────────────────────────
      int rowIndex = headerRowIndex + 1;
      double totalGross = 0.0;
      double totalEmpSS = 0.0;
      double totalEmployerSS = 0.0;
      double totalAllSS = 0.0;

      for (int i = 0; i < records.length; i++) {
        final r = records[i];
        totalGross += r.grossWage;
        totalEmpSS += r.employeeSocialSecurity;
        totalEmployerSS += r.employerSocialSecurity;
        totalAllSS += r.totalSocialSecurity;

        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
            .value = IntCellValue(i + 1);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex))
            .value = TextCellValue(r.formattedIdCard);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex))
            .value = TextCellValue(r.displayName);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex))
            .value = TextCellValue(r.wageType == 'DAILY' ? 'รายวัน' : 'รายเดือน');
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex))
            .value = TextCellValue(r.wageRateText);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIndex))
            .value = DoubleCellValue(r.workDays);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: rowIndex))
            .value = DoubleCellValue(r.leaveDays);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 7, rowIndex: rowIndex))
            .value = DoubleCellValue(r.grossWage);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 8, rowIndex: rowIndex))
            .value = DoubleCellValue(r.employeeSocialSecurity);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: rowIndex))
            .value = DoubleCellValue(r.employerSocialSecurity);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 10, rowIndex: rowIndex))
            .value = DoubleCellValue(r.totalSocialSecurity);

        rowIndex++;
      }

      // ── แถวสรุปผลรวม (Total Row) ──────────────────────────────
      final totalRowIndex = rowIndex;
      final totalLabelCell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRowIndex));
      totalLabelCell.value = TextCellValue('รวมทั้งสิ้น (${records.length} คน)');
      totalLabelCell.cellStyle = CellStyle(
        bold: true,
        backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
      );

      sheet.cell(CellIndex.indexByColumnRow(
          columnIndex: 7, rowIndex: totalRowIndex))
        ..value = DoubleCellValue(totalGross)
        ..cellStyle = CellStyle(
          bold: true,
          fontColorHex: ExcelColor.fromHexString('#1E3A5F'),
          backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
        );

      sheet.cell(CellIndex.indexByColumnRow(
          columnIndex: 8, rowIndex: totalRowIndex))
        ..value = DoubleCellValue(totalEmpSS)
        ..cellStyle = CellStyle(
          bold: true,
          backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
        );

      sheet.cell(CellIndex.indexByColumnRow(
          columnIndex: 9, rowIndex: totalRowIndex))
        ..value = DoubleCellValue(totalEmployerSS)
        ..cellStyle = CellStyle(
          bold: true,
          backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
        );

      sheet.cell(CellIndex.indexByColumnRow(
          columnIndex: 10, rowIndex: totalRowIndex))
        ..value = DoubleCellValue(totalAllSS)
        ..cellStyle = CellStyle(
          bold: true,
          fontColorHex: ExcelColor.fromHexString('#0D6EFD'),
          backgroundColorHex: ExcelColor.fromHexString('#F0F4F8'),
        );

      // ── ปรับความกว้างคอลัมน์ ──────────────────────────────
      final widths = [
        8.0, // ลำดับ
        22.0, // เลข ปชช
        26.0, // ชื่อ สกุล
        14.0, // ประเภท
        16.0, // อัตรา
        16.0, // วันทำงาน
        14.0, // วันลา
        22.0, // ค่าจ้างรวม
        20.0, // สปส. ลูกจ้าง
        20.0, // สปส. นายจ้าง
        20.0, // รวมนำส่ง
      ];
      for (int i = 0; i < widths.length; i++) {
        sheet.setColumnWidth(i, widths[i]);
      }

      // ── บันทึกไฟล์ลงเครื่องและเปิดไฟล์ ──────────────────────────────
      final dir = await getApplicationDocumentsDirectory();
      final dateStr = DateFormat('yyyyMM').format(month);
      final outputPath =
          '${dir.path}\\Social_Security_Report_${dateStr}_${DateFormat('HHmmss').format(DateTime.now())}.xlsx';

      final fileBytes = excel.encode();
      if (fileBytes != null) {
        try {
          File(outputPath)
            ..createSync(recursive: true)
            ..writeAsBytesSync(fileBytes);
        } on FileSystemException catch (fse) {
          if (fse.osError?.errorCode == 32) {
            throw Exception(
                'ไม่สามารถบันทึกไฟล์ได้ เนื่องจากไฟล์เปิดค้างไว้อยู่ กรุณาปิดไฟล์ก่อนทำการ Export ใหม่ครับ');
          }
          rethrow;
        }

        debugPrint('✅ [MonthlyPayrollSummary] Excel saved: $outputPath');
        OpenFile.open(outputPath);
        return outputPath;
      }
      return null;
    } catch (e, stack) {
      LoggerService.error('MonthlyPayrollSummary',
          'Failed to export monthly social security to Excel', e, stack);
      rethrow;
    }
  }

  static String _getThaiMonthYear(DateTime dt) {
    const thaiMonths = [
      'มกราคม',
      'กุมภาพันธ์',
      'มีนาคม',
      'เมษายน',
      'พฤษภาคม',
      'มิถุนายน',
      'กรกฎาคม',
      'สิงหาคม',
      'กันยายน',
      'ตุลาคม',
      'พฤศจิกายน',
      'ธันวาคม'
    ];
    final monthName = thaiMonths[dt.month - 1];
    final yearThai = dt.year + 543;
    return '$monthName $yearThai';
  }
}
