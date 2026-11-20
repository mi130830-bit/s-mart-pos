import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';

import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

class SubstituteReceiptItem {
  final DateTime date;
  final String description;
  final double amount;
  final String reasonNoReceipt; // เช่น ทางด่วนไม่มีบิล, วินมอเตอร์ไซค์, ร้านแผงลอยไม่มีใบเสร็จ

  SubstituteReceiptItem({
    required this.date,
    required this.description,
    required this.amount,
    required this.reasonNoReceipt,
  });
}

class SubstituteReceiptPdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    required String documentNo,
    required DateTime date,
    required String claimantName,
    required String claimantPosition,
    required List<SubstituteReceiptItem> items,
    String? note,
    String approverName = 'นายมิติ (กรรมการผู้จัดการ)',
  }) async {
    if (claimantName.trim().isEmpty || claimantPosition.trim().isEmpty ||
        items.isEmpty || items.any((item) => item.description.trim().isEmpty ||
        item.reasonNoReceipt.trim().isEmpty || !item.amount.isFinite || item.amount <= 0)) {
      throw ArgumentError('Invalid claimant, items or amounts');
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
    final shopTaxId = shopInfo.taxId.isNotEmpty ? shopInfo.taxId : 'XXXXXXXXXXXXX';

    double totalAmount = 0.0;
    for (var itm in items) {
      totalAmount += itm.amount;
    }

    final bahtText = ThaiBahtText.format(totalAmount);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(30),
        build: (pw.Context context) {
          return <pw.Widget>[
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
                        pw.Text('เลขประจำตัวผู้เสียภาษี: $shopTaxId',
                            style: style('small')),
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
                          border: pw.Border.all(
                              color: PdfColors.blueGrey800, width: 1.5),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text('ร่างใบรับรองแทนใบเสร็จรับเงิน',
                            style: style('h3', color: PdfColors.blueGrey900)),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text('ฉบับร่าง — รอตรวจหลักฐานประกอบ',
                          style: style('small', color: PdfColors.grey700)),
                      pw.SizedBox(height: 6),
                      pw.Text('เลขที่: $documentNo',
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

              // Claimant Certification Notice Box
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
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
                        pw.Text('ข้าพเจ้า: ', style: style('body-bold')),
                        pw.Text(claimantName, style: style('body-bold')),
                        pw.SizedBox(width: 20),
                        pw.Text('ตำแหน่ง: ', style: style('body-bold')),
                        pw.Text(claimantPosition, style: style('body')),
                        pw.SizedBox(width: 20),
                        pw.Text('สังกัด: ', style: style('body-bold')),
                        pw.Text(shopName, style: style('body')),
                      ],
                    ),
                    pw.SizedBox(height: 6),
                    pw.Text(
                      'ขอรับรองว่า รายจ่ายตามรายการข้างล่างนี้ เป็นรายจ่ายที่เกิดขึ้นจริงเพื่อประโยชน์ของกิจการ $shopName โดยไม่อาจเรียกใบเสร็จรับเงินจากผู้รับเงินได้ โดยต้องมีหลักฐานพิสูจน์ผู้รับเงินและความเกี่ยวข้องกับกิจการประกอบ',
                      style: style('body', color: PdfColors.blueGrey800),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),

              // Items Table
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400),
                columnWidths: {
                  0: const pw.FixedColumnWidth(35),
                  1: const pw.FixedColumnWidth(75),
                  2: const pw.FlexColumnWidth(5),
                  3: const pw.FixedColumnWidth(100),
                  4: const pw.FixedColumnWidth(120),
                },
                children: [
                  pw.TableRow(
                    decoration:
                        const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      tableHeader('ลำดับ'),
                      tableHeader('วัน/เดือน/ปี'),
                      tableHeader('รายละเอียดรายจ่าย (Description)'),
                      tableHeader('จำนวนเงิน (บาท)'),
                      tableHeader('เหตุผลที่ไม่มีใบเสร็จ'),
                    ],
                  ),
                  ...items.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final itm = entry.value;
                    return pw.TableRow(
                      children: [
                        tableCell('$idx', align: pw.TextAlign.center),
                        tableCell(DateFormat('dd/MM/yy').format(itm.date),
                            align: pw.TextAlign.center),
                        tableCell(itm.description, align: pw.TextAlign.left),
                        tableCell(NumberFormat('#,##0.00').format(itm.amount),
                            align: pw.TextAlign.right),
                        tableCell(itm.reasonNoReceipt,
                            align: pw.TextAlign.left),
                      ],
                    );
                  }),
                ],
              ),

              // Total Amount Box
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border(
                    left: const pw.BorderSide(color: PdfColors.grey400),
                    right: const pw.BorderSide(color: PdfColors.grey400),
                    bottom: const pw.BorderSide(color: PdfColors.grey400),
                  ),
                ),
                padding: const pw.EdgeInsets.symmetric(
                    horizontal: 10, vertical: 8),
                child: pw.Row(
                  children: [
                    pw.Text('รวมเงินทั้งสิ้น (ตัวอักษร): ',
                        style: style('body-bold')),
                    pw.Text(bahtText,
                        style: style('body-bold', color: PdfColors.blueGrey900)),
                    pw.SizedBox(height: 24),
                    pw.Text('รวมเงิน: ', style: style('body-bold')),
                    pw.Text('฿${NumberFormat('#,##0.00').format(totalAmount)}',
                        style: style('h3', color: PdfColors.blueGrey900)),
                  ],
                ),
              ),

              if (note != null && note.isNotEmpty) ...[
                pw.SizedBox(height: 10),
                pw.Text('หมายเหตุ: $note',
                    style: style('small', color: PdfColors.grey700)),
              ],

              pw.SizedBox(height: 24),

              // Signatures (2 Columns)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  pw.Column(
                    children: [
                      pw.Container(width: 170, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 5),
                      pw.Text('ลงชื่อ ..........................................',
                          style: style('small')),
                      pw.Text('($claimantName)', style: style('body-bold')),
                      pw.Text('ผู้จ่ายเงิน / ผู้ขอเบิก',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('ตำแหน่ง: $claimantPosition',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('วันที่ ..... / ..... / .........',
                          style: style('small')),
                    ],
                  ),
                  pw.Column(
                    children: [
                      pw.Container(width: 170, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 5),
                      pw.Text('ลงชื่อ ..........................................',
                          style: style('small')),
                      pw.Text('($approverName)', style: style('body-bold')),
                      pw.Text('ผู้อนุมัติจ่าย (Authorized Director)',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('ตำแหน่ง: กรรมการผู้จัดการ',
                          style: style('small', color: PdfColors.grey700)),
                      pw.Text('วันที่ ..... / ..... / .........',
                          style: style('small')),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 14),
            ];
        },
      ),
    );

    return pdf.save();
  }
}
