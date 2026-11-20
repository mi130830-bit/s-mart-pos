import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

/// แถวรายการจ่ายค่าแรงรายสัปดาห์สำหรับใบสำคัญจ่ายเงินสด
class WeeklyPayrollVoucherRow {
  final int? employeeId;
  final String employeeName;
  final String idCard;
  final String position;
  final String roleType;
  final double workDays;
  final double dailyWage;
  final double bonusOrOt;
  final double deductions;

  const WeeklyPayrollVoucherRow({
    this.employeeId,
    required this.employeeName,
    this.idCard = '',
    this.position = '',
    this.roleType = '',
    required this.workDays,
    required this.dailyWage,
    this.bonusOrOt = 0.0,
    this.deductions = 0.0,
  });

  double get regularWageTotal => workDays * dailyWage;
  double get grossPay => regularWageTotal + bonusOrOt;
  double get netPay => grossPay - deductions;

  static String defaultPositionForRole(
      String roleType, String currentPosition) {
    final trimmed = currentPosition.trim();
    if (trimmed.isNotEmpty && trimmed != '-') {
      return trimmed;
    }
    switch (roleType.toUpperCase()) {
      case 'DRIVER':
        return 'พนักงานขับรถขนส่ง';
      case 'GAS_STATION':
        return 'พนักงานบริการหน้าลาน';
      default:
        return 'พนักงานขาย/บริการหน้าร้าน';
    }
  }
}

/// สร้าง PDF ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (A4 แนวนอน)
class WeeklyPayrollVoucherPdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    required String documentNo,
    required DateTime periodStart,
    required DateTime periodEnd,
    required DateTime payDate,
    required List<WeeklyPayrollVoucherRow> rows,
    String approverName = 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
    String payerName = 'ฝ่ายการเงิน / แคชเชียร์',
    String note = '',
  }) async {
    if (rows.isEmpty) {
      throw ArgumentError('ต้องมีรายชื่อพนักงานอย่างน้อย 1 รายการ');
    }

    await loadFonts();
    final pdf = pw.Document();

    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = shopInfo.name.isNotEmpty
        ? shopInfo.name
        : 'บริษัท ส.บริการ ท่าข้าม จำกัด';
    final shopAddress = shopInfo.address.isNotEmpty
        ? shopInfo.address
        : '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150';
    final rawTaxId = shopInfo.taxId.trim();
    final shopTaxId =
        (rawTaxId.isNotEmpty && !rawTaxId.toUpperCase().contains('X'))
            ? rawTaxId
            : '0675569002388';

    final numFmt = NumberFormat('#,##0.00');
    final dayFmt = NumberFormat('#,##0.##');
    final dateFmt = DateFormat('dd/MM/yyyy');

    final totalDays = rows.fold<double>(0.0, (s, r) => s + r.workDays);
    final totalRegularWage =
        rows.fold<double>(0.0, (s, r) => s + r.regularWageTotal);
    final totalBonusOrOt = rows.fold<double>(0.0, (s, r) => s + r.bonusOrOt);
    final totalGross = rows.fold<double>(0.0, (s, r) => s + r.grossPay);
    final totalDeduct = rows.fold<double>(0.0, (s, r) => s + r.deductions);
    final totalNet = rows.fold<double>(0.0, (s, r) => s + r.netPay);
    final bahtText = ThaiBahtText.format(totalNet);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(22),
        build: (pw.Context context) {
          return <pw.Widget>[
            // Header
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(shopName,
                          style: style('body-bold').copyWith(fontSize: 15)),
                      pw.SizedBox(height: 2),
                      pw.Text(shopAddress,
                          style: style('small').copyWith(fontSize: 10)),
                      pw.Text('เลขประจำตัวผู้เสียภาษี: $shopTaxId',
                          style: style('small').copyWith(fontSize: 10)),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.indigo800),
                        borderRadius: pw.BorderRadius.circular(4),
                        color: PdfColors.indigo50,
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text(
                            'ใบสำคัญจ่ายเงินสด / ทะเบียนจ่ายค่าแรงงานรายสัปดาห์',
                            style: style('body-bold',
                                    color: PdfColors.indigo900)
                                .copyWith(fontSize: 13),
                          ),
                          pw.Text(
                            'CASH PAYMENT VOUCHER & WEEKLY PAYROLL REGISTER (เอกสารประกอบรายจ่าย ม.65 ตรี (3), (18) และเงินได้ ม.40(1))',
                            style: style('small', color: PdfColors.indigo700)
                                .copyWith(fontSize: 8),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'เลขที่ใบสำคัญจ่าย: $documentNo   |   งวดค่าแรง: ${dateFmt.format(periodStart)} - ${dateFmt.format(periodEnd)}',
                      style: style('body-bold').copyWith(fontSize: 9.5),
                    ),
                    pw.Text(
                      'วันที่จ่ายเงิน: ${dateFmt.format(payDate)}   |   วิธีจ่ายเงิน: เงินสด (Cash)',
                      style: style('small').copyWith(fontSize: 9.5),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 10),

            // 12-Column Accounting Standard Payroll Table
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
              columnWidths: {
                0: const pw.FixedColumnWidth(22), // ที่
                1: const pw.FlexColumnWidth(2.2), // ชื่อ - นามสกุล พนักงาน
                2: const pw.FixedColumnWidth(82), // เลขประจำตัวประชาชน
                3: const pw.FlexColumnWidth(1.2), // ตำแหน่ง/แผนก
                4: const pw.FixedColumnWidth(36), // วันทำงาน
                5: const pw.FixedColumnWidth(44), // อัตรา/วัน
                6: const pw.FixedColumnWidth(52), // ค่าแรงปกติ
                7: const pw.FixedColumnWidth(44), // OT/เพิ่ม
                8: const pw.FixedColumnWidth(54), // รวมรับ (Gross)
                9: const pw.FixedColumnWidth(48), // หัก สปส./เบิก
                10: const pw.FixedColumnWidth(56), // รับสุทธิ (Net)
                11: const pw.FixedColumnWidth(96), // ลายมือชื่อผู้รับเงิน / วันที่
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _hdrCell('ที่'),
                    _hdrCell('ชื่อ - นามสกุล พนักงาน'),
                    _hdrCell('เลขประจำตัวประชาชน'),
                    _hdrCell('ตำแหน่ง/แผนก'),
                    _hdrCell('วันทำงาน'),
                    _hdrCell('อัตรา/วัน'),
                    _hdrCell('ค่าแรงปกติ'),
                    _hdrCell('OT/เพิ่ม'),
                    _hdrCell('รวมรับ (Gross)'),
                    _hdrCell('หัก สปส./เบิก'),
                    _hdrCell('รับสุทธิ (Net)'),
                    _hdrCell('ลายมือชื่อผู้รับเงิน / วันที่'),
                  ],
                ),
                for (var i = 0; i < rows.length; i++)
                  pw.TableRow(
                    verticalAlignment: pw.TableCellVerticalAlignment.middle,
                    children: [
                      _txtCell('${i + 1}', align: pw.TextAlign.center),
                      _txtCell(rows[i].employeeName),
                      _txtCell(
                        rows[i].idCard.trim().isEmpty
                            ? '.................................'
                            : rows[i].idCard.trim(),
                        align: pw.TextAlign.center,
                      ),
                      _txtCell(
                        WeeklyPayrollVoucherRow.defaultPositionForRole(
                            rows[i].roleType, rows[i].position),
                      ),
                      _txtCell(dayFmt.format(rows[i].workDays),
                          align: pw.TextAlign.center),
                      _txtCell(numFmt.format(rows[i].dailyWage),
                          align: pw.TextAlign.right),
                      _txtCell(numFmt.format(rows[i].regularWageTotal),
                          align: pw.TextAlign.right),
                      _txtCell(numFmt.format(rows[i].bonusOrOt),
                          align: pw.TextAlign.right),
                      _txtCell(numFmt.format(rows[i].grossPay),
                          align: pw.TextAlign.right),
                      _txtCell(numFmt.format(rows[i].deductions),
                          align: pw.TextAlign.right),
                      _txtCell(numFmt.format(rows[i].netPay),
                          align: pw.TextAlign.right, bold: true),
                      _txtCell('', height: 22),
                    ],
                  ),
                // Totals Row
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                  children: [
                    _txtCell(''),
                    _txtCell('รวมทั้งสิ้น (${rows.length} คน)', bold: true),
                    _txtCell(''),
                    _txtCell(''),
                    _txtCell(dayFmt.format(totalDays),
                        align: pw.TextAlign.center, bold: true),
                    _txtCell(''),
                    _txtCell(numFmt.format(totalRegularWage),
                        align: pw.TextAlign.right, bold: true),
                    _txtCell(numFmt.format(totalBonusOrOt),
                        align: pw.TextAlign.right, bold: true),
                    _txtCell(numFmt.format(totalGross),
                        align: pw.TextAlign.right, bold: true),
                    _txtCell(numFmt.format(totalDeduct),
                        align: pw.TextAlign.right, bold: true),
                    _txtCell(numFmt.format(totalNet),
                        align: pw.TextAlign.right, bold: true),
                    _txtCell(''),
                  ],
                ),
              ],
            ),

            pw.SizedBox(height: 8),
            pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('รวมจ่ายเงินสดสุทธิ (ตัวอักษร): ($bahtText)',
                      style: style('body-bold').copyWith(fontSize: 10.5)),
                  pw.Text('฿${numFmt.format(totalNet)}',
                      style: style('body-bold').copyWith(fontSize: 12)),
                ],
              ),
            ),

            if (note.trim().isNotEmpty) ...[
              pw.SizedBox(height: 5),
              pw.Text('หมายเหตุ: $note',
                  style: style('small').copyWith(fontSize: 9)),
            ],

            pw.SizedBox(height: 6),
            // 2-Column Revenue Dept Compliance & Accounting Journal Summary
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 3,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(6),
                    decoration: pw.BoxDecoration(
                      border:
                          pw.Border.all(color: PdfColors.grey400, width: 0.5),
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'คำรับรองผู้รับเงินและหลักฐานประกอบตามประมวลรัษฎากร',
                          style: style('body-bold').copyWith(fontSize: 8.5),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'คำรับรองผู้รับเงิน: ข้าพเจ้าผู้มีรายชื่อตามทะเบียนข้างต้น ขอรับรองว่าได้รับเงินค่าจ้างแรงงาน (เงินได้พึงประเมินตามมาตรา 40(1)) เป็นเงินสดตามยอดรับสุทธิครบถ้วนถูกต้องแล้ว จึงลงลายมือชื่อไว้เป็นหลักฐาน',
                          style: style('small', color: PdfColors.grey800)
                              .copyWith(fontSize: 8),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'เอกสารอ้างอิงประกอบการลงบัญชี: [/] บันทึกเวลาทำงาน (Attendance Log) จากระบบ POS  [/] สำเนาบัตรประชาชนลูกจ้างในแฟ้มทะเบียนประวัติพนักงาน',
                          style: style('small', color: PdfColors.grey800)
                              .copyWith(fontSize: 8),
                        ),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  flex: 2,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(6),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.indigo50,
                      border:
                          pw.Border.all(color: PdfColors.indigo200, width: 0.5),
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'สรุปรายการบันทึกบัญชี — สำหรับสำนักงานบัญชี',
                          style: style('body-bold', color: PdfColors.indigo900)
                              .copyWith(fontSize: 8.5),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'เดบิต ค่าแรงงานพนักงานรายวัน (Gross): ฿${numFmt.format(totalGross)}',
                          style: style('small').copyWith(fontSize: 8),
                        ),
                        pw.Text(
                          'เครดิต เงินประกันสังคม/เงินเบิกล่วงหน้าหักสะสม: ฿${numFmt.format(totalDeduct)}',
                          style: style('small').copyWith(fontSize: 8),
                        ),
                        pw.Text(
                          'เครดิต เงินสด (จ่ายสุทธิตามใบสำคัญจ่ายนี้): ฿${numFmt.format(totalNet)}',
                          style: style('body-bold').copyWith(fontSize: 8.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            pw.SizedBox(height: 16),

            // Signature Row
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _signatureBox('ผู้จัดทำ / ผู้จ่ายเงิน', payerName),
                _signatureBox('ผู้ตรวจสอบ / ฝ่ายบัญชี',
                    '(........................................)'),
                _signatureBox('ผู้อนุมัติจ่าย', approverName),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget _hdrCell(String text) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: pw.Text(
          text,
          style: style('body-bold').copyWith(fontSize: 8),
          textAlign: pw.TextAlign.center,
        ),
      );

  pw.Widget _txtCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
    bool bold = false,
    double? height,
  }) =>
      pw.Container(
        height: height,
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        alignment: align == pw.TextAlign.center
            ? pw.Alignment.center
            : align == pw.TextAlign.right
                ? pw.Alignment.centerRight
                : pw.Alignment.centerLeft,
        child: pw.Text(
          text,
          style:
              (bold ? style('body-bold') : style('body')).copyWith(fontSize: 8.5),
          textAlign: align,
        ),
      );

  pw.Widget _signatureBox(String title, String name) => pw.Column(
        children: [
          pw.Text('ลงชื่อ .................................................... $title',
              style: style('small').copyWith(fontSize: 9)),
          pw.SizedBox(height: 4),
          pw.Text('($name)', style: style('small').copyWith(fontSize: 9)),
          pw.Text('วันที่ ........../........../..........',
              style: style('small').copyWith(fontSize: 9)),
        ],
      );
}
