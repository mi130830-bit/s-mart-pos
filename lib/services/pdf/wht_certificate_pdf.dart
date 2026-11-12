import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/shop_info.dart';
import '../../models/wht_record.dart';
import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

/// Official Thai Revenue Department 50 Tawi Certificate (หนังสือรับรองการหักภาษี ณ ที่จ่าย).
class WhtCertificatePdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    required WhtRecord record,
    ShopInfo? shopInfoOverride,
    String bookNo = '01',
    int seqInForm = 1,
    String signerName = '',
  }) async {
    final shopInfo = shopInfoOverride ?? await ShopInfoService().getShopInfo();
    final missing = record.validateForCertificate(shopInfo);
    if (missing.isNotEmpty) {
      throw ArgumentError('ข้อมูลไม่ครบสำหรับออกใบ 50 ทวิ: ${missing.join(', ')}');
    }

    await loadFonts();
    final pdf = pw.Document();
    final nf = NumberFormat('#,##0.00');
    final option = WhtIncomeOption.byCode(record.incomeTypeCode);
    final payDateStr = _formatThaiDate(record.paymentDate);
    final issueDateStr = _formatThaiDate(DateTime.now());
    final taxText = ThaiBahtText.format(record.whtAmount);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) {
          return pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(width: 1.2, color: PdfColors.black),
            ),
            padding: const pw.EdgeInsets.all(14),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // ── Top Header ──
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          pw.Text(
                            'หนังสือรับรองการหักภาษี ณ ที่จ่าย',
                            style: _b(14),
                          ),
                          pw.Text(
                            'ตามมาตรา 50 ทวิ แห่งประมวลรัษฎากร',
                            style: _s(10),
                          ),
                        ],
                      ),
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text('เล่มที่  $bookNo', style: _s(9.5)),
                        pw.Text('เลขที่  ${record.docNo}', style: _b(9.5)),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 8),

                // ── ส่วนที่ 1: ผู้มีหน้าที่หักภาษี ณ ที่จ่าย ──
                _buildPartyBox(
                  title: 'ผู้มีหน้าที่หักภาษี ณ ที่จ่าย :',
                  name: shopInfo.name.trim(),
                  taxId: _formatTaxId(shopInfo.taxId),
                  address: shopInfo.address.trim(),
                ),
                pw.SizedBox(height: 6),

                // ── ส่วนที่ 2: ผู้ถูกหักภาษี ณ ที่จ่าย ──
                _buildPartyBox(
                  title: 'ผู้ถูกหักภาษี ณ ที่จ่าย :',
                  name: record.payeeName.trim(),
                  taxId: _formatTaxId(record.payeeTaxId),
                  address: record.payeeAddress.trim(),
                  extraWidget: pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 5),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('ลำดับที่  $seqInForm  ในแบบ  ',
                            style: _s(9)),
                        pw.Expanded(
                          child: pw.Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            children: [
                              _checkbox('(1) ภ.ง.ด.1ก', false),
                              _checkbox('(2) ภ.ง.ด.1ก พิเศษ', false),
                              _checkbox('(3) ภ.ง.ด.2', false),
                              _checkbox('(4) ภ.ง.ด.3', record.formType == 'PND3'),
                              _checkbox('(5) ภ.ง.ด.2ก', false),
                              _checkbox('(6) ภ.ง.ด.3ก', false),
                              _checkbox('(7) ภ.ง.ด.53', record.formType == 'PND53'),
                              if (record.formType == 'PND1')
                                _checkbox('ภ.ง.ด.1', true),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(height: 8),

                // ── ตารางรายการเงินได้พึงประเมินที่จ่าย ──
                pw.Table(
                  border: pw.TableBorder.all(width: 0.7, color: PdfColors.black),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(4.8),
                    1: const pw.FlexColumnWidth(1.5),
                    2: const pw.FlexColumnWidth(1.7),
                    3: const pw.FlexColumnWidth(1.7),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        _th('ประเภทเงินได้พึงประเมินที่จ่าย'),
                        _th('วัน เดือน ปี\nที่จ่าย'),
                        _th('จำนวนเงินที่จ่าย'),
                        _th('ภาษีที่หัก\nและนำส่งไว้'),
                      ],
                    ),
                    _incomeRow(
                      '1. เงินเดือน ค่าจ้าง เบี้ยเลี้ยง โบนัส ฯลฯ ตามมาตรา 40(1)',
                      active: option.sectionNo == '1',
                      dateStr: payDateStr,
                      grossStr: nf.format(record.grossAmount),
                      taxStr: nf.format(record.whtAmount),
                    ),
                    _incomeRow(
                      '2. ค่าธรรมเนียม ค่านายหน้า ฯลฯ ตามมาตรา 40(2)',
                      active: option.sectionNo == '2',
                      dateStr: payDateStr,
                      grossStr: nf.format(record.grossAmount),
                      taxStr: nf.format(record.whtAmount),
                    ),
                    _incomeRow(
                      '3. ค่าแห่งลิขสิทธิ์ ฯลฯ ตามมาตรา 40(3)',
                      active: false,
                      dateStr: '',
                      grossStr: '',
                      taxStr: '',
                    ),
                    _incomeRow(
                      '4. (ก) ดอกเบี้ย ฯลฯ ตามมาตรา 40(4)(ก)\n    (ข) เงินปันผล ส่วนแบ่งกำไร ฯลฯ ตามมาตรา 40(4)(ข)',
                      active: false,
                      dateStr: '',
                      grossStr: '',
                      taxStr: '',
                    ),
                    _incomeRow(
                      '5. การจ่ายเงินได้ที่ต้องหักภาษี ณ ที่จ่าย ตามคำสั่งกรมสรรพากร\n    ที่ออกตามมาตรา 3 เตรส (เช่น ค่าเช่า ค่าบริการ ค่าขนส่ง ค่าโฆษณา)\n    ระบุ: ${option.sectionNo == '5' ? record.incomeDescription : '-'} (${(record.whtRate * 100).toStringAsFixed(record.whtRate * 100 % 1 == 0 ? 0 : 2)}%)',
                      active: option.sectionNo == '5',
                      dateStr: payDateStr,
                      grossStr: nf.format(record.grossAmount),
                      taxStr: nf.format(record.whtAmount),
                    ),
                    _incomeRow(
                      '6. อื่นๆ (ระบุ) ${option.sectionNo == '6' ? record.incomeDescription : '.......................................................'}',
                      active: option.sectionNo == '6',
                      dateStr: payDateStr,
                      grossStr: nf.format(record.grossAmount),
                      taxStr: nf.format(record.whtAmount),
                    ),
                    // Total Row
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(
                            'รวมเงินที่จ่ายและภาษีที่หักนำส่ง',
                            style: _b(9.5),
                            textAlign: pw.TextAlign.right,
                          ),
                        ),
                        pw.SizedBox(),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(
                            nf.format(record.grossAmount),
                            style: _b(9.5),
                            textAlign: pw.TextAlign.right,
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text(
                            nf.format(record.whtAmount),
                            style: _b(9.5),
                            textAlign: pw.TextAlign.right,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 6),

                // ── จำนวนเงินตัวอักษร ──
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8, vertical: 6),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(width: 0.7, color: PdfColors.black),
                  ),
                  child: pw.Row(
                    children: [
                      pw.Text('รวมเงินภาษีที่หักนำส่ง (ตัวอักษร) :  ',
                          style: _b(9.5)),
                      pw.Expanded(
                        child: pw.Text(taxText, style: _b(9.5)),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 6),

                // ── ผู้จ่ายเงิน ──
                pw.Container(
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(width: 0.7, color: PdfColors.black),
                  ),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('ผู้จ่ายเงิน  ', style: _b(9.5)),
                      pw.Expanded(
                        child: pw.Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            _checkbox('(1) หัก ณ ที่จ่าย',
                                record.payerCondition == 'WITHHOLD'),
                            _checkbox('(2) ออกให้ตลอดไป',
                                record.payerCondition == 'PAY_ALWAYS'),
                            _checkbox('(3) ออกให้ครั้งเดียว',
                                record.payerCondition == 'PAY_ONCE'),
                            _checkbox('(4) อื่นๆ',
                                record.payerCondition == 'OTHER'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 10),

                // ── คำรับรองและลายเซ็น ──
                pw.Container(
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(width: 0.7, color: PdfColors.black),
                  ),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'ขอรับรองว่าข้อความและตัวเลขดังกล่าวข้างต้นถูกต้องตรงกับความจริงทุกประการ',
                              style: _s(9),
                            ),
                            pw.SizedBox(height: 18),
                            pw.Text(
                              'วันที่ออกหนังสือรับรอง :  $issueDateStr',
                              style: _s(9),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(width: 20),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          pw.Text('ลงชื่อ .................................................... ผู้จ่ายเงิน',
                              style: _s(9)),
                          pw.SizedBox(height: 4),
                          pw.Text(
                            signerName.trim().isNotEmpty
                                ? '( ${signerName.trim()} )'
                                : '( ${shopInfo.name.trim()} )',
                            style: _s(9),
                          ),
                          pw.Text('ผู้มีหน้าที่หักภาษี ณ ที่จ่าย', style: _s(8.5)),
                        ],
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'หมายเหตุ : เลขประจำตัวผู้เสียภาษีอากร (13 หลัก) ใช้เลขประจำตัวประชาชนสำหรับบุคคลธรรมดา หรือเลขทะเบียนนิติบุคคลสำหรับนิติบุคคล',
                  style: _s(8),
                ),
              ],
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  pw.Widget _buildPartyBox({
    required String title,
    required String name,
    required String taxId,
    required String address,
    pw.Widget? extraWidget,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(width: 0.7, color: PdfColors.black),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(title, style: _b(9.5)),
              pw.Text('เลขประจำตัวผู้เสียภาษีอากร :  $taxId',
                  style: _b(9.5)),
            ],
          ),
          pw.SizedBox(height: 3),
          pw.Text('ชื่อ :  $name', style: _s(9.5)),
          pw.SizedBox(height: 2),
          pw.Text('ที่อยู่ :  $address', style: _s(9)),
          if (extraWidget != null) extraWidget,
        ],
      ),
    );
  }

  pw.Widget _checkbox(String label, bool checked) {
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 9,
          height: 9,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(
            border: pw.Border.all(width: 0.7, color: PdfColors.black),
          ),
          child: checked
              ? pw.Text('X', style: _b(7))
              : pw.SizedBox(),
        ),
        pw.SizedBox(width: 4),
        pw.Text(label, style: _s(8.5)),
      ],
    );
  }

  pw.Widget _th(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: pw.Text(text,
          style: _b(9), textAlign: pw.TextAlign.center),
    );
  }

  pw.TableRow _incomeRow(
    String label, {
    required bool active,
    required String dateStr,
    required String grossStr,
    required String taxStr,
  }) {
    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: pw.Text(label, style: active ? _b(8.5) : _s(8.5)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          child: pw.Text(
            active ? dateStr : '',
            style: _s(8.5),
            textAlign: pw.TextAlign.center,
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: pw.Text(
            active ? grossStr : '',
            style: active ? _b(8.5) : _s(8.5),
            textAlign: pw.TextAlign.right,
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: pw.Text(
            active ? taxStr : '',
            style: active ? _b(8.5) : _s(8.5),
            textAlign: pw.TextAlign.right,
          ),
        ),
      ],
    );
  }

  pw.TextStyle _s(double fontSize) => pw.TextStyle(
        font: PdfTemplate.baseFont ?? pw.Font.helvetica(),
        fontSize: fontSize,
      );

  pw.TextStyle _b(double fontSize) => pw.TextStyle(
        font: PdfTemplate.boldFont ?? pw.Font.helveticaBold(),
        fontSize: fontSize,
      );

  String _formatTaxId(String raw) {
    final d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.length != 13) return raw;
    return '${d[0]}-${d.substring(1, 5)}-${d.substring(5, 10)}-${d.substring(10, 12)}-${d[12]}';
  }

  String _formatThaiDate(DateTime d) {
    final beYear = d.year + 543;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/$beYear';
  }
}
