import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';

import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

class PaymentVoucherItem {
  final String description;
  final double amount;
  final double whtRate; // 0.05 = 5%, 0.03 = 3%, 0.0 = 0%
  final String? note;

  PaymentVoucherItem({
    required this.description,
    required this.amount,
    this.whtRate = 0.0,
    this.note,
  });

  double get whtAmount => (amount * whtRate);
  double get netAmount => amount - whtAmount;
}

class PaymentVoucherPdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    bool isDraft = true,
    required String voucherNo,
    required DateTime date,
    required String payeeName,
    required String payeeIdCard,
    required String payeeAddress,
    required List<PaymentVoucherItem> items,
    String paymentMethod = 'โอนเงินผ่านบัญชีธนาคาร',
    String? bankName,
    String? bankAccountNo,
    String? note,
    String payerSignerName = 'นายมิติ (กรรมการผู้จัดการ)',
  }) async {
    if (payeeName.trim().isEmpty || items.isEmpty || items.any((item) =>
        item.description.trim().isEmpty || !item.amount.isFinite || item.amount <= 0 ||
        !item.whtRate.isFinite || item.whtRate < 0 || item.whtRate > 1)) {
      throw ArgumentError('Invalid voucher payee, items or amounts');
    }
    await loadFonts();
    final pdf = pw.Document();

    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = shopInfo.name.isNotEmpty
        ? shopInfo.name
        : 'รอยืนยันชื่อกิจการ';
    final shopAddress = shopInfo.address.isNotEmpty
        ? shopInfo.address
        : '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150';
    final shopPhone = shopInfo.phone.isNotEmpty ? shopInfo.phone : '-';
    final shopTaxId = shopInfo.taxId.isNotEmpty ? shopInfo.taxId : 'XXXXXXXXXXXXX';

    double grossTotal = 0.0;
    double whtTotal = 0.0;
    double netTotal = 0.0;

    for (var item in items) {
      grossTotal += item.amount;
      whtTotal += item.whtAmount;
      netTotal += item.netAmount;
    }

    final bahtText = ThaiBahtText.format(isDraft ? grossTotal : netTotal);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header Row
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(shopName, style: style('h2')),
                        pw.SizedBox(height: 2),
                        pw.Text(shopAddress, style: style('small')),
                        pw.Text(
                            'เลขประจำตัวผู้เสียภาษี: $shopTaxId | โทร: $shopPhone',
                            style: style('small')),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(
                              color: PdfColors.blueGrey800, width: 1.5),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(isDraft ? 'ร่างใบสำคัญรับเงิน' : 'ใบสำคัญรับเงิน',
                            style: style('h3', color: PdfColors.blueGrey900)),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(isDraft ? 'DRAFT - NOT PROOF OF PAYMENT' : 'PAYMENT VOUCHER',
                          style: style('small', color: PdfColors.grey700)),
                      pw.SizedBox(height: 6),
                      pw.Text('เลขที่ร่าง: $voucherNo',
                          style: style('body-bold')),
                      pw.Text(
                          'วันที่: ${DateFormat('dd/MM/yyyy').format(date)}',
                          style: style('body')),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Divider(thickness: 1, color: PdfColors.grey400),
              pw.SizedBox(height: 6),

              // Payee Information Box
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: PdfColors.grey300),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      children: [
                        pw.Text('ข้าพเจ้า (ผู้รับเงิน): ',
                            style: style('body-bold')),
                        pw.Text(payeeName, style: style('body')),
                        pw.SizedBox(width: 20),
                        pw.Text('เลขบัตรประจำตัวประชาชน: ',
                            style: style('body-bold')),
                        pw.Text(payeeIdCard.isNotEmpty ? payeeIdCard : '-',
                            style: style('body')),
                      ],
                    ),
                    pw.SizedBox(height: 4),
                    pw.Row(
                      children: [
                        pw.Text('ที่อยู่: ', style: style('body-bold')),
                        pw.Expanded(
                          child: pw.Text(
                              payeeAddress.isNotEmpty ? payeeAddress : '-',
                              style: style('body')),
                        ),
                      ],
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                        'ได้รับเงินจาก $shopName ถูกต้องตามรายการดังต่อไปนี้:',
                        style: style('body-bold', color: PdfColors.blueGrey800)),
                  ],
                ),
              ),
              pw.SizedBox(height: 10),

              // Items Table
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400),
                columnWidths: {
                  0: const pw.FixedColumnWidth(35),
                  1: const pw.FlexColumnWidth(5),
                  2: const pw.FixedColumnWidth(85),
                  3: const pw.FixedColumnWidth(85),
                  4: const pw.FixedColumnWidth(95),
                },
                children: [
                  pw.TableRow(
                    decoration:
                        const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      tableHeader('ลำดับ'),
                      tableHeader('รายการจ่าย (Description)'),
                      tableHeader('จำนวนเงิน (บ.)'),
                      tableHeader('หัก ณ ที่จ่าย'),
                      tableHeader('ยอดจ่ายสุทธิ (บ.)'),
                    ],
                  ),
                  ...items.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final itm = entry.value;
                    final whtPercent = (itm.whtRate * 100).toStringAsFixed(0);
                    final whtText = isDraft ? 'รอยืนยัน' : itm.whtRate > 0
                        ? '$whtPercent% (${NumberFormat('#,##0.00').format(itm.whtAmount)})'
                        : '0.00 (0%)';

                    return pw.TableRow(
                      children: [
                        tableCell('$idx', align: pw.TextAlign.center),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(5),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(itm.description,
                                  style: style('body-bold')),
                              if (itm.note != null && itm.note!.isNotEmpty)
                                pw.Text(itm.note!,
                                    style: style('small',
                                        color: PdfColors.grey700)),
                            ],
                          ),
                        ),
                        tableCell(NumberFormat('#,##0.00').format(itm.amount),
                            align: pw.TextAlign.right),
                        tableCell(whtText, align: pw.TextAlign.right),
                        tableCell(
                            NumberFormat('#,##0.00').format(itm.netAmount),
                            align: pw.TextAlign.right),
                      ],
                    );
                  }),
                ],
              ),

              // Totals Summary Box
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border(
                    left: const pw.BorderSide(color: PdfColors.grey400),
                    right: const pw.BorderSide(color: PdfColors.grey400),
                    bottom: const pw.BorderSide(color: PdfColors.grey400),
                  ),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 6,
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.all(8),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Row(
                              children: [
                                pw.Text('จำนวนเงินตัวอักษร: ',
                                    style: style('body-bold')),
                                pw.Text(bahtText,
                                    style: style('body-bold',
                                        color: PdfColors.blueGrey800)),
                              ],
                            ),
                            pw.SizedBox(height: 4),
                            pw.Row(
                              children: [
                                pw.Text('การชำระเงิน: ',
                                    style: style('small',
                                        color: PdfColors.grey800)),
                                pw.Text(
                                    '$paymentMethod ${bankName != null ? '($bankName)' : ''} ${bankAccountNo != null ? 'เลขที่: $bankAccountNo' : ''}',
                                    style: style('small')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(
                              left: pw.BorderSide(color: PdfColors.grey400)),
                        ),
                        child: pw.Column(
                          children: [
                            pw.Row(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('รวมเงินทั้งสิ้น:',
                                    style: style('small')),
                                pw.Text(
                                    NumberFormat('#,##0.00').format(grossTotal),
                                    style: style('body-bold')),
                              ],
                            ),
                            if (!isDraft && whtTotal > 0) ...[
                              pw.SizedBox(height: 2),
                              pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text('หัก ณ ที่จ่าย:',
                                      style: style('small',
                                          color: PdfColors.red800)),
                                  pw.Text(
                                      '-${NumberFormat('#,##0.00').format(whtTotal)}',
                                      style: style('small',
                                          color: PdfColors.red800)),
                                ],
                              ),
                            ],
                            pw.Divider(thickness: 0.5, color: PdfColors.grey400),
                            pw.Row(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('ยอดจ่ายสุทธิ:',
                                    style: style('body-bold')),
                                pw.Text(
                                    isDraft ? 'รอยืนยัน' : '฿${NumberFormat('#,##0.00').format(netTotal)}',
                                    style: style('h3',
                                        color: PdfColors.blueGrey900)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 8),
              if (note != null && note.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Text('หมายเหตุ: $note',
                      style: style('small', color: PdfColors.grey700)),
                ),

              pw.Spacer(),

              // Certification Notice
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: pw.BoxDecoration(
                  color: PdfColors.amber50,
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: PdfColors.amber200),
                ),
                child: pw.Text(
                  '* ฉบับร่างเตรียมเอกสาร ต้องตรวจผู้รับ วันจ่าย สัญญา หลักฐานรับเงิน/ชำระเงินจริง และภาษีหัก ณ ที่จ่ายก่อนใช้งาน ไม่ใช่หนังสือรับรอง 50 ทวิ',
                  style: style('small', color: PdfColors.amber900),
                ),
              ),
              pw.SizedBox(height: 14),

              // Signature Section (3 Columns)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  pw.Column(
                    children: [
                      pw.Container(width: 140, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 4),
                      pw.Text('ลงชื่อ ..........................................',
                          style: style('small')),
                      pw.Text('($payeeName)', style: style('body-bold')),
                      pw.Text('ผู้รับเงิน (Payee)',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('วันที่ ..... / ..... / .........',
                          style: style('small')),
                    ],
                  ),
                  pw.Column(
                    children: [
                      pw.Container(width: 140, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 4),
                      pw.Text('ลงชื่อ ..........................................',
                          style: style('small')),
                      pw.Text('(เจ้าหน้าที่การเงิน/ผู้จ่ายเงิน)',
                          style: style('body')),
                      pw.Text('ผู้จ่ายเงิน (Payer)',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('วันที่ ..... / ..... / .........',
                          style: style('small')),
                    ],
                  ),
                  pw.Column(
                    children: [
                      pw.Container(width: 140, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 4),
                      pw.Text('ลงชื่อ ..........................................',
                          style: style('small')),
                      pw.Text('($payerSignerName)', style: style('body-bold')),
                      pw.Text('ผู้อนุมัติจ่าย (Authorized Director)',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('วันที่ ..... / ..... / .........',
                          style: style('small')),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 10),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }
}
