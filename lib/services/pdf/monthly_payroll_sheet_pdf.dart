import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../repositories/hr/monthly_payroll_sheet_repository.dart';
import 'pdf_template.dart';

/// Pure black-and-white A4 Portrait PDF generator for monthly individual payroll
/// sheets (1 person per page) supporting both Weekly (Mon–Sat) and Monthly (1–31)
/// staff, plus an optional month-end summary register page for the accountant.
class MonthlyPayrollSheetPdfGenerator extends PdfTemplate {
  static const List<String> _thaiMonths = [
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
    'ธันวาคม',
  ];

  Future<Uint8List> generate({
    required MonthlyPayrollSheetState state,
    bool includeAccountingSummary = true,
  }) async {
    if (state.items.isEmpty) {
      throw ArgumentError('ไม่พบรายชื่อพนักงานในชุดเอกสารเดือนนี้');
    }

    await loadFonts();
    final pdf = pw.Document();
    final numFmt = NumberFormat('#,##0.00');

    final parts = state.yearMonth.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final beYear = year + 543;
    final monthLabel = '${_thaiMonths[month - 1]} $beYear';
    final lastDay = DateTime(year, month + 1, 0).day;
    final startCal = '01/${month.toString().padLeft(2, '0')}/$beYear';
    final endCal =
        '${lastDay.toString().padLeft(2, '0')}/${month.toString().padLeft(2, '0')}/$beYear';

    final isCompany = state.schemaName == 'sorborikan_company';
    final companyName = isCompany
        ? 'บริษัท ส.บริการ ท่าข้าม จำกัด (สำนักงานใหญ่)'
        : 'ร้าน ส.บริการ ท่าข้าม (กิจการเดิม)';
    const companyAddress =
        'เลขที่ 923/1 หมู่ที่ 1 ถนนชมฐีรเวช ตำบลท่าข้าม อำเภอชนแดน จังหวัดเพชรบูรณ์ 67150';
    final taxId = isCompany ? '0675569002388' : '-';

    for (final emp in state.items) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 26),
          build: (_) => emp.isMonthly
              ? _buildMonthlyEmployeePage(
                  emp: emp,
                  companyName: companyName,
                  companyAddress: companyAddress,
                  taxId: taxId,
                  monthLabel: monthLabel,
                  startCal: startCal,
                  endCal: endCal,
                  numFmt: numFmt,
                )
              : _buildWeeklyEmployeePage(
                  emp: emp,
                  weeks: state.weeks,
                  companyName: companyName,
                  companyAddress: companyAddress,
                  taxId: taxId,
                  monthLabel: monthLabel,
                  numFmt: numFmt,
                ),
        ),
      );
    }

        if (includeAccountingSummary) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 26),
          build: (_) => _buildSummaryPage(
            items: state.items,
            companyName: companyName,
            companyAddress: companyAddress,
            taxId: taxId,
            monthLabel: monthLabel,
            startCal: startCal,
            endCal: endCal,
            numFmt: numFmt,
          ),
        ),
      );
    }

    return pdf.save();
  }

  pw.Widget _buildHeader({
    required String companyName,
    required String companyAddress,
    required String taxId,
    required String badgeTitle,
    required String line1,
    required String line2,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 7),
      margin: const pw.EdgeInsets.only(bottom: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfColors.black, width: 1.2),
        ),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  companyName,
                  style: style('body-bold', color: PdfColors.black)
                      .copyWith(fontSize: 12),
                ),
                pw.Text(
                  companyAddress,
                  style: style('small', color: PdfColors.black)
                      .copyWith(fontSize: 8.8),
                ),
                pw.Text(
                  'เลขประจำตัวผู้เสียภาษีอากร: $taxId',
                  style: style('small', color: PdfColors.black)
                      .copyWith(fontSize: 8.8),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.1),
                ),
                child: pw.Text(
                  badgeTitle,
                  style: style('body-bold', color: PdfColors.black)
                      .copyWith(fontSize: 10.5),
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                line1,
                style: style('small', color: PdfColors.black)
                    .copyWith(fontSize: 8.8),
              ),
              pw.Text(
                line2,
                style: style('small', color: PdfColors.black)
                    .copyWith(fontSize: 8.8),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildWeeklyEmployeePage({
    required MonthlyPayrollSheetItem emp,
    required List<MonthlyPayrollWeek> weeks,
    required String companyName,
    required String companyAddress,
    required String taxId,
    required String monthLabel,
    required NumberFormat numFmt,
  }) {
    final idShow = emp.idCard.trim().isNotEmpty
        ? emp.idCard.trim()
        : '.......................................';

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _buildHeader(
          companyName: companyName,
          companyAddress: companyAddress,
          taxId: taxId,
          badgeTitle: 'ใบสำคัญจ่ายค่าจ้างรายบุคคล (รายสัปดาห์ จ–ส)',
          line1: 'เลขที่เอกสาร: ${emp.docNo}',
          line2: 'ประจำเดือน: $monthLabel | [ ] เงินสด  [ ] โอนบัญชี',
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          margin: const pw.EdgeInsets.only(bottom: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Column(
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'ชื่อ - นามสกุล: ${emp.employeeName}',
                    style: style('body-bold', color: PdfColors.black)
                        .copyWith(fontSize: 9.2),
                  ),
                  pw.Text(
                    'เลขประจำตัวประชาชน: $idShow',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                ],
              ),
              pw.SizedBox(height: 3),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'ตำแหน่งงาน: ${emp.position}',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                  pw.Text(
                    'อัตราค่าจ้างปกติ: วันละ ${numFmt.format(emp.rateAmount)} บาท (ม.40(1))',
                    style: style('body-bold', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
          columnWidths: const {
            0: pw.FixedColumnWidth(36),
            1: pw.FixedColumnWidth(84),
            2: pw.FixedColumnWidth(46),
            3: pw.FixedColumnWidth(26),
            4: pw.FixedColumnWidth(38),
            5: pw.FixedColumnWidth(44),
            6: pw.FixedColumnWidth(38),
            7: pw.FixedColumnWidth(46),
            8: pw.FixedColumnWidth(40),
            9: pw.FixedColumnWidth(46),
            10: pw.FlexColumnWidth(1),
          },
          children: [
            pw.TableRow(
              children: [
                _hdr('งวดที่'),
                _hdr('ช่วงปฏิบัติงาน (จ–ส)'),
                _hdr('วันจ่าย (เสาร์)'),
                _hdr('วัน'),
                _hdr('อัตรา/วัน'),
                _hdr('ค่าจ้างปกติ'),
                _hdr('OT/เพิ่ม'),
                _hdr('รวมเงินได้'),
                _hdr('หัก สปส.5%'),
                _hdr('รับสุทธิ'),
                _hdr('ลายมือชื่อผู้รับเงิน / วันที่'),
              ],
            ),
            for (final w in weeks)
              pw.TableRow(
                verticalAlignment: pw.TableCellVerticalAlignment.middle,
                children: [
                  _cell('งวดที่ ${w.weekNo}', align: pw.TextAlign.center),
                  _cell(
                    '${_shortThai(w.startDate)} – ${_shortThai(w.endDate)}',
                    align: pw.TextAlign.center,
                  ),
                  _cell(_shortThai(w.payDate), align: pw.TextAlign.center),
                  _cell('', height: 28),
                  _cell(numFmt.format(emp.rateAmount),
                      align: pw.TextAlign.right),
                  _cell(''),
                  _cell(''),
                  _cell(''),
                  _cell(''),
                  _cell(''),
                  _cell('', height: 28),
                ],
              ),
            pw.TableRow(
              verticalAlignment: pw.TableCellVerticalAlignment.middle,
              children: [
                _cell('รวมทั้งเดือน', bold: true, align: pw.TextAlign.center),
                _cell('(สรุปยอดประจำเดือนในใบเดียว)',
                    bold: true, align: pw.TextAlign.center),
                _cell('—', align: pw.TextAlign.center),
                _cell('', height: 24),
                _cell('—', align: pw.TextAlign.center),
                _cell(''),
                _cell(''),
                _cell(''),
                _cell(''),
                _cell(''),
                _cell('—', align: pw.TextAlign.center),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'รวมเงินรับสุทธิทั้งเดือน (ตัวอักษร): (............................................................................)',
                style: style('body-bold', color: PdfColors.black)
                    .copyWith(fontSize: 9),
              ),
              pw.Text(
                'รับสุทธิรวม: ...................... บาท',
                style: style('body-bold', color: PdfColors.black)
                    .copyWith(fontSize: 9),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 7),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Text(
            'หลักเกณฑ์: แยกจัดทำ 1 คนต่อ 1 แผ่น/เดือน เพื่อรักษาความลับค่าจ้างระหว่างพนักงาน โดยตัดรอบรายสัปดาห์วันจันทร์–เสาร์ และนำทุกงวดวันเสาร์ที่จ่ายเงินในเดือน $monthLabel เข้ารวมเป็นยอดประจำเดือนเพื่อกระทบยอด สปส.1-10 (เพดาน 17,500 บาท สูงสุด 875 บาท/เดือน) และ ภ.ง.ด.1',
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.4),
          ),
        ),
        pw.SizedBox(height: 22),
        _sigRow3(
          'ผู้จัดทำ / ผู้จ่ายเงิน',
          '(.......................................)',
          'ผู้ตรวจสอบ',
          '(.......................................)',
          'ผู้อนุมัติจ่าย',
          '(นายมิติ สิริอารีย์)',
        ),
      ],
    );
  }

  pw.Widget _buildMonthlyEmployeePage({
    required MonthlyPayrollSheetItem emp,
    required String companyName,
    required String companyAddress,
    required String taxId,
    required String monthLabel,
    required String startCal,
    required String endCal,
    required NumberFormat numFmt,
  }) {
    final idShow = emp.idCard.trim().isNotEmpty
        ? emp.idCard.trim()
        : '.......................................';

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _buildHeader(
          companyName: companyName,
          companyAddress: companyAddress,
          taxId: taxId,
          badgeTitle: 'ใบสำคัญจ่ายเงินเดือนรายบุคคล (รายเดือน)',
          line1: 'เลขที่เอกสาร: ${emp.docNo}',
          line2: 'งวดเงินเดือน: $startCal – $endCal',
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          margin: const pw.EdgeInsets.only(bottom: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Column(
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'ชื่อ - นามสกุล: ${emp.employeeName}',
                    style: style('body-bold', color: PdfColors.black)
                        .copyWith(fontSize: 9.2),
                  ),
                  pw.Text(
                    'เลขประจำตัวประชาชน: $idShow',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                ],
              ),
              pw.SizedBox(height: 3),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'ตำแหน่งงาน: ${emp.position}',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                  pw.Text(
                    'อัตราเงินเดือน: เดือนละ ${numFmt.format(emp.rateAmount)} บาท (ม.40(1))',
                    style: style('body-bold', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                ],
              ),
              pw.SizedBox(height: 3),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'วิธีรับเงิน: [ ] เงินสด  [ ] โอนเข้าบัญชีธนาคารของพนักงาน',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                  pw.Text(
                    emp.isSocialSecurity
                        ? 'ประกันสังคม ม.33: ขึ้นทะเบียนผู้ประกันตน (5%)'
                        : 'ประกันสังคม ม.33: ไม่อยู่ในบังคับ ม.33',
                    style: style('small', color: PdfColors.black)
                        .copyWith(fontSize: 9),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
          columnWidths: const {
            0: pw.FlexColumnWidth(2.2),
            1: pw.FlexColumnWidth(1.0),
            2: pw.FlexColumnWidth(2.2),
            3: pw.FlexColumnWidth(1.0),
          },
          children: [
            pw.TableRow(
              children: [
                _hdr('รายการเงินได้ (Earnings)'),
                _hdr('จำนวนเงิน (บาท)'),
                _hdr('รายการหัก (Deductions)'),
                _hdr('จำนวนเงิน (บาท)'),
              ],
            ),
            pw.TableRow(
              children: [
                _cell('1. เงินเดือนปกติ ($startCal – $endCal)', height: 24),
                _cell(numFmt.format(emp.rateAmount), align: pw.TextAlign.right),
                _cell('1. เงินสมทบประกันสังคม ม.33 (5%)'),
                _cell(''),
              ],
            ),
            pw.TableRow(
              children: [
                _cell('2. ค่าล่วงเวลา (OT) / เบี้ยขยัน', height: 24),
                _cell(''),
                _cell('2. ภาษีเงินได้หัก ณ ที่จ่าย (ภ.ง.ด.1)'),
                _cell(''),
              ],
            ),
            pw.TableRow(
              children: [
                _cell('3. เงินเพิ่ม / โบนัส / อื่นๆ (ถ้ามี)', height: 24),
                _cell(''),
                _cell('3. หักเงินเบิกล่วงหน้า / อื่นๆ'),
                _cell(''),
              ],
            ),
            pw.TableRow(
              children: [
                _cell('รวมเงินได้ทั้งสิ้น', bold: true, height: 24),
                _cell(''),
                _cell('รวมรายการหักทั้งสิ้น', bold: true),
                _cell(''),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'เงินรับสุทธิประจำเดือน (ตัวอักษร): (............................................................................)',
                style: style('body-bold', color: PdfColors.black)
                    .copyWith(fontSize: 9),
              ),
              pw.Text(
                'เงินรับสุทธิ: ...................... บาท',
                style: style('body-bold', color: PdfColors.black)
                    .copyWith(fontSize: 9),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 7),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Text(
            'คำรับรองของผู้รับเงิน: ข้าพเจ้าขอรับรองว่าได้รับเงินเดือนประจำเดือน $monthLabel ครบถ้วนถูกต้องแล้ว (แยก 1 คนต่อ 1 แผ่น/เดือน เพื่อรักษาความลับค่าจ้างและข้อมูลส่วนบุคคล)',
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.5),
          ),
        ),
        pw.SizedBox(height: 24),
        _sigRow3(
          'ผู้รับเงิน',
          '(${emp.employeeName})',
          'ผู้จัดทำ / ผู้จ่ายเงิน',
          '(.......................................)',
          'ผู้อนุมัติจ่าย',
          '(นายมิติ สิริอารีย์)',
        ),
      ],
    );
  }

  pw.Widget _buildSummaryPage({
    required List<MonthlyPayrollSheetItem> items,
    required String companyName,
    required String companyAddress,
    required String taxId,
    required String monthLabel,
    required String startCal,
    required String endCal,
    required NumberFormat numFmt,
  }) {
    final tReg = items.fold<double>(0.0, (s, e) => s + e.regularPay);
    final tOt = items.fold<double>(0.0, (s, e) => s + e.otOrExtra);
    final tGross = items.fold<double>(0.0, (s, e) => s + e.grossPay);
    final tSsoE = items.fold<double>(0.0, (s, e) => s + e.ssoEmployee);
    final tSsoR = items.fold<double>(0.0, (s, e) => s + e.ssoEmployer);
    final tWht = items.fold<double>(0.0, (s, e) => s + e.whtPnd1);
    final tNet = items.fold<double>(0.0, (s, e) => s + e.netPay);
    final dayFmt = NumberFormat('#,##0.##');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _buildHeader(
          companyName: companyName,
          companyAddress: companyAddress,
          taxId: taxId,
          badgeTitle: 'ทะเบียนสรุปเงินเดือน ค่าจ้าง ประกันสังคม และ ภ.ง.ด.1',
          line1: 'ประจำเดือน: $monthLabel (งวด $startCal – $endCal)',
          line2: 'เอกสารสรุปภายในสำหรับนำส่งสำนักงานบัญชีเท่านั้น',
        ),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
          columnWidths: const {
            0: pw.FixedColumnWidth(20),
            1: pw.FlexColumnWidth(2.1),
            2: pw.FixedColumnWidth(66),
            3: pw.FixedColumnWidth(50),
            4: pw.FixedColumnWidth(40),
            5: pw.FixedColumnWidth(52),
            6: pw.FixedColumnWidth(44),
            7: pw.FixedColumnWidth(44),
            8: pw.FixedColumnWidth(40),
            9: pw.FixedColumnWidth(54),
          },
          children: [
            pw.TableRow(
              children: [
                _hdr('ที่'),
                _hdr('ชื่อ - นามสกุล'),
                _hdr('รอบจ่าย / วัน'),
                _hdr('ค่าจ้าง/เงินเดือน'),
                _hdr('OT/เพิ่ม'),
                _hdr('รวมเงินได้'),
                _hdr('สปส.ลูกจ้าง'),
                _hdr('สปส.นายจ้าง'),
                _hdr('ภ.ง.ด.1'),
                _hdr('รับสุทธิ'),
              ],
            ),
            for (int i = 0; i < items.length; i++)
              pw.TableRow(
                verticalAlignment: pw.TableCellVerticalAlignment.middle,
                children: [
                  _cell('${i + 1}', align: pw.TextAlign.center),
                  _cell(items[i].employeeName, height: 22),
                  _cell(
                    items[i].isMonthly
                        ? 'รายเดือน'
                        : 'รายสัปดาห์ (${dayFmt.format(items[i].workDays)} วัน)',
                    align: pw.TextAlign.center,
                  ),
                  _cell(numFmt.format(items[i].regularPay),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].otOrExtra),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].grossPay),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].ssoEmployee),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].ssoEmployer),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].whtPnd1),
                      align: pw.TextAlign.right),
                  _cell(numFmt.format(items[i].netPay),
                      align: pw.TextAlign.right, bold: true),
                ],
              ),
            pw.TableRow(
              children: [
                _cell('', height: 22),
                _cell('รวมทั้งสิ้นประจำเดือน (${items.length} ราย)',
                    bold: true),
                _cell(''),
                _cell(numFmt.format(tReg),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tOt),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tGross),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tSsoE),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tSsoR),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tWht),
                    align: pw.TextAlign.right, bold: true),
                _cell(numFmt.format(tNet),
                    align: pw.TextAlign.right, bold: true),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.black, width: 0.8),
          ),
          child: pw.Text(
            'สรุปยอดนำส่งประจำเดือน: เงินสมทบประกันสังคม (สปส.1-10) รวมสองฝ่าย ${numFmt.format(tSsoE + tSsoR)} บาท '
            '(ลูกจ้าง ${numFmt.format(tSsoE)} + นายจ้าง ${numFmt.format(tSsoR)} | เกณฑ์ ม.33 ร้อยละ 5 ฐาน 1,650–17,500 บาท สูงสุด 875 บาท/คน/เดือน ตามกฎกระทรวงปี 2569–2571) '
            '| ภาษีหัก ณ ที่จ่าย (ภ.ง.ด.1) รวม ${numFmt.format(tWht)} บาท',
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.3),
          ),
        ),
        pw.SizedBox(height: 20),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          children: [
            _sigBlock('ผู้จัดทำรายงาน', '(.......................................)'),
            _sigBlock('ผู้รับรองความถูกต้อง', '(นายมิติ สิริอารีย์)'),
          ],
        ),
      ],
    );
  }

  pw.Widget _hdr(String text) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 4),
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: style('body-bold', color: PdfColors.black)
              .copyWith(fontSize: 7.8),
        ),
      );

  pw.Widget _cell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    double? height,
  }) =>
      pw.Container(
        height: height,
        alignment: align == pw.TextAlign.center
            ? pw.Alignment.center
            : (align == pw.TextAlign.right
                ? pw.Alignment.centerRight
                : pw.Alignment.centerLeft),
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: pw.Text(
          text,
          textAlign: align,
          style: style(bold ? 'body-bold' : 'small', color: PdfColors.black)
              .copyWith(fontSize: 7.8),
        ),
      );

  pw.Widget _sigRow3(
    String role1,
    String name1,
    String role2,
    String name2,
    String role3,
    String name3,
  ) =>
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(child: _sigBlock(role1, name1)),
          pw.Expanded(child: _sigBlock(role2, name2)),
          pw.Expanded(child: _sigBlock(role3, name3)),
        ],
      );

  pw.Widget _sigBlock(String role, String name) => pw.Column(
        children: [
          pw.Text(
            'ลงชื่อ .................................. $role',
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.5),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            name,
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.5),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'วันที่ ....... / ....... / ...........',
            style: style('small', color: PdfColors.black)
                .copyWith(fontSize: 8.2),
          ),
        ],
      );

  String _shortThai(String iso) {
    if (iso.length < 10) return iso;
    final p = iso.substring(0, 10).split('-');
    final be = (int.parse(p[0]) + 543).toString();
    return '${p[2]}/${p[1]}/${be.substring(be.length - 2)}';
  }
}
