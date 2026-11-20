import 'dart:io';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import '../../models/hr/employee_profile.dart';
import 'attendance_report_service.dart';

class AttendanceReportExport {
  static Excel workbook(Map<EmployeeProfile, List<AttendanceReportDay>> reports,
      DateTime start, DateTime end, DateTime generatedAt) {
    final book = Excel.createExcel();
    book.delete('Sheet1');
    final summary = book['สรุป'];
    final detail = book['รายละเอียดรายวัน'];
    final period =
        '${DateFormat('dd/MM/yyyy').format(start)} - ${DateFormat('dd/MM/yyyy').format(end)}';
    for (final sheet in [summary, detail]) {
      sheet.appendRow([
        TextCellValue(
            'บริษัท ส.บริการ ท่าข้าม จำกัด (เลขประจำตัวผู้เสียภาษี 0675569002388) — รายงานลงเวลา $period')
      ]);
      sheet.appendRow([
        TextCellValue(
            'ข้อมูล ณ ${DateFormat('dd/MM/yyyy HH:mm').format(generatedAt)}; ยอดถึงวันนี้; วันมาทำงานนับวันที่มีเวลาเข้า; 0.5 วัน = ครึ่งวัน; วันลาและวันขาดนับตามสัดส่วน ไม่รวมวันหยุด')
      ]);
    }
    summary.appendRow([
      'รหัส',
      'ชื่อพนักงาน',
      'ช่วงเวลา',
      'จำนวนวันที่มาทำงาน',
      'จำนวนวันที่ขาดงาน',
      'จำนวนวันลา',
      ...attendanceLeaveTypes.values.map((type) => '$type (วัน)'),
      'หมายเหตุ'
    ].map(TextCellValue.new).toList());
    detail.appendRow([
      'รหัส',
      'ชื่อพนักงาน',
      'วันที่',
      'สถานะ',
      'เข้า',
      'ออก',
      'วิธีลงเวลา',
      'จำนวนวันที่ขาดงาน',
      'จำนวนวันลา',
      'รายละเอียดใบลา',
      'หมายเหตุ'
    ].map(TextCellValue.new).toList());
    for (final entry in reports.entries) {
      final emp = entry.key;
      final name = emp.displayName ?? 'พนักงาน ${emp.id}';
      void addSummary(String label, List<AttendanceReportDay> days) {
        summary.appendRow([
          IntCellValue(emp.id),
          TextCellValue(name),
          TextCellValue(label),
          IntCellValue(days.where((d) => d.present).length),
          DoubleCellValue(days.fold(0.0, (a, d) => a + d.absent)),
          DoubleCellValue(days.fold(0.0, (a, d) => a + d.leaveDays)),
          ...attendanceLeaveTypes.keys.map((type) => DoubleCellValue(
              days.fold(0.0, (a, d) => a + (d.leaveByType[type] ?? 0)))),
          TextCellValue(attendanceAbsenceExempt(emp)
              ? 'เจ้าของร้าน: ยกเว้นการนับขาดจากการไม่ลงเวลา'
              : emp.hireDate == null
                  ? 'ไม่ระบุวันเริ่มงาน: ตรวจสอบยอดขาดย้อนหลัง'
                  : ''),
        ]);
      }

      if (start.month != end.month) {
        for (var month = 1; month <= 12; month++) {
          addSummary('$month/${start.year}',
              entry.value.where((d) => d.date.month == month).toList());
        }
      }
      addSummary(
          start.month == end.month
              ? '${start.month}/${start.year}'
              : 'รวมปี ${start.year}',
          entry.value);
      for (final day in entry.value) {
        String time(DateTime? value) =>
            value == null ? '' : DateFormat('HH:mm').format(value);
        detail.appendRow([
          IntCellValue(emp.id),
          TextCellValue(name),
          TextCellValue(DateFormat('yyyy-MM-dd').format(day.date)),
          TextCellValue(day.status),
          TextCellValue(time(day.log?.clockIn)),
          TextCellValue(time(day.log?.clockOut)),
          TextCellValue(day.log?.method ?? ''),
          DoubleCellValue(day.absent),
          DoubleCellValue(day.leaveDays),
          TextCellValue(day.leaves
              .map((l) =>
                  '${attendanceLeaveLabel(l)} [${l.status}] ${l.reason ?? ''}')
              .join('; ')),
          TextCellValue([day.log?.note, day.log?.overrideReason]
              .whereType<String>()
              .join('; ')),
        ]);
      }
    }
    for (final sheet in [summary, detail]) {
      sheet.setRowHeight(2, 30);
      for (var col = 0; col < sheet.maxColumns; col++) {
        sheet.setColumnWidth(col, col == 1 || col >= 9 ? 32 : 20);
        sheet
                .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 2))
                .cellStyle =
            CellStyle(
                bold: true,
                backgroundColorHex: ExcelColor.fromHexString('#E2EFDA'));
      }
    }
    final signOff = book['รับรองเอกสาร'];
    signOff.appendRow([
      TextCellValue('บริษัท ส.บริการ ท่าข้าม จำกัด (เลขประจำตัวผู้เสียภาษี 0675569002388)')
    ]);
    signOff.appendRow([TextCellValue('ใบรับรองรายงานการลงเวลาทำงาน ประจำงวด $period')]);
    signOff.appendRow([
      TextCellValue(
          'จำนวนพนักงานในรายงาน ${reports.length} คน | ข้อมูล ณ ${DateFormat('dd/MM/yyyy HH:mm').format(generatedAt)}')
    ]);
    signOff.appendRow([]);
    signOff.appendRow([
      TextCellValue('ลงชื่อ .................................................... ผู้จัดทำ'),
      TextCellValue(''),
      TextCellValue('ลงชื่อ .................................................... ผู้อนุมัติ'),
    ]);
    signOff.appendRow([
      TextCellValue('(นางสาวอรพรรณ ยิ้มเปีย) ผู้จัดการฝ่ายทรัพยากรบุคคล/การเงิน'),
      TextCellValue(''),
      TextCellValue('(นายมิติ สิริอารีย์) กรรมการผู้จัดการ'),
    ]);
    signOff.setColumnWidth(0, 42);
    signOff.setColumnWidth(1, 10);
    signOff.setColumnWidth(2, 42);
    book.setDefaultSheet('สรุป');
    return book;
  }

  static Future<String?> save(
      Map<EmployeeProfile, List<AttendanceReportDay>> reports,
      DateTime start,
      DateTime end,
      DateTime generatedAt) async {
    final path = await FilePicker.platform.saveFile(
        dialogTitle: 'ส่งออกรายงานลงเวลา',
        fileName:
            'Attendance_${DateFormat('yyyyMMdd').format(start)}_${DateFormat('yyyyMMdd').format(end)}.xlsx',
        type: FileType.custom,
        allowedExtensions: ['xlsx']);
    if (path == null) return null;
    final output = path.toLowerCase().endsWith('.xlsx') ? path : '$path.xlsx';
    final bytes = workbook(reports, start, end, generatedAt).encode();
    if (bytes == null) throw StateError('ไม่สามารถสร้างไฟล์ Excel');
    await File(output).writeAsBytes(bytes, flush: true);
    return output;
  }
}
