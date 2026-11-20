import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/order_item.dart';
import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

/// ตัวสร้างไฟล์ PDF ใบเสนอราคา (QUOTATION) มาตรฐานหน่วยงานราชการ / อบต. / บริษัท
class QuotationPdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    required String quotationNo,
    required DateTime issueDate,
    required int validDays,
    required String paymentTerm,
    required String customerName,
    required String customerAddress,
    required String customerTaxId,
    required String customerPhone,
    required String attentionTo,
    required List<OrderItem> items,
    double discount = 0.0,
    required double grandTotal,
    required bool includeVat,
    double vatRate = 7.0,
    String? remark,
    String proposerName = 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
  }) async {
    await loadFonts();
    final pdf = pw.Document();

    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = shopInfo.name.isNotEmpty
        ? shopInfo.name
        : 'บริษัท ส.บริการ ท่าข้าม จำกัด';
    final shopAddress = shopInfo.address.isNotEmpty
        ? shopInfo.address
        : '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150';
    final shopPhone = shopInfo.phone;
    final shopTaxId = shopInfo.taxId.isNotEmpty ? shopInfo.taxId : '-';

    final dateFmt = DateFormat('dd/MM/yyyy');
    final numFmt = NumberFormat('#,##0.00');
    final qtyFmt = NumberFormat('#,##0.##');

    final validUntil = issueDate.add(Duration(days: validDays));

    final double finalTotal = grandTotal;
    final double netBeforeVat = includeVat
        ? (((finalTotal * 100 / (100 + vatRate)) * 100).round() / 100)
        : finalTotal;
    final double vatAmount = includeVat
        ? (((finalTotal - netBeforeVat) * 100).round() / 100)
        : 0.0;
    final bahtText = ThaiBahtText.format(finalTotal);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context context) {
          return <pw.Widget>[
            // 1. Header
            buildHeader(
              'ใบเสนอราคา',
              'QUOTATION',
              [
                pw.Row(
                  children: [
                    pw.Text(shopName, style: style('h2')),
                    pw.SizedBox(width: 6),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      decoration: pw.BoxDecoration(
                        border:
                            pw.Border.all(color: PdfColors.grey700, width: 0.5),
                        borderRadius: pw.BorderRadius.circular(2),
                      ),
                      child: pw.Text('สำนักงานใหญ่', style: style('small')),
                    ),
                  ],
                ),
                pw.SizedBox(height: 2),
                pw.Text(shopAddress, style: style('body')),
                pw.Text('เลขประจำตัวผู้เสียภาษี: $shopTaxId',
                    style: style('bold')),
                if (shopPhone.isNotEmpty)
                  pw.Text('โทรศัพท์: $shopPhone', style: style('body')),
              ],
              [
                pw.Text('เลขที่: $quotationNo', style: style('bold')),
                pw.Text('วันที่: ${dateFmt.format(issueDate)}',
                    style: style('body')),
                pw.Text(
                    'ยืนราคา $validDays วัน (ถึง ${dateFmt.format(validUntil)})',
                    style: style('body')),
                pw.Text('เงื่อนไขชำระเงิน: $paymentTerm', style: style('body')),
              ],
            ),

            // 2. ข้อมูลผู้รับใบเสนอราคา (หน่วยงาน อบต. / ลูกค้า)
            pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 8),
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: 6,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (attentionTo.trim().isNotEmpty) ...[
                          pw.Text('เรียน: ${attentionTo.trim()}',
                              style: style('bold')),
                          pw.SizedBox(height: 2),
                        ],
                        pw.Text(
                            'หน่วยงาน / ลูกค้า: ${customerName.trim().isNotEmpty ? customerName.trim() : "-"}',
                            style: style('bold')),
                        pw.SizedBox(height: 2),
                        pw.Text(
                            'ที่อยู่: ${customerAddress.trim().isNotEmpty ? customerAddress.trim() : "-"}',
                            style: style('body')),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 12),
                  pw.Expanded(
                    flex: 4,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                            'เลขประจำตัวผู้เสียภาษี: ${customerTaxId.trim().isNotEmpty ? customerTaxId.trim() : "-"}',
                            style: style('body')),
                        pw.SizedBox(height: 2),
                        pw.Text(
                            'โทรศัพท์: ${customerPhone.trim().isNotEmpty ? customerPhone.trim() : "-"}',
                            style: style('body')),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            pw.Text(
              'มีความยินดีขอเสนอราคาสินค้าและรายการวัสดุก่อสร้าง ตามรายละเอียดดังต่อไปนี้:',
              style: style('small'),
            ),
            pw.SizedBox(height: 6),

            // 3. ตารางสินค้า
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
              columnWidths: {
                0: const pw.FixedColumnWidth(30), // ลำดับ
                1: const pw.FlexColumnWidth(4.5), // รายการ
                2: const pw.FixedColumnWidth(55), // จำนวน
                3: const pw.FixedColumnWidth(78), // ราคา/หน่วย
                4: const pw.FixedColumnWidth(88), // จำนวนเงิน
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    tableHeader('ลำดับ'),
                    tableHeader('รายการสินค้า / รายละเอียด (Description)'),
                    tableHeader('จำนวน'),
                    tableHeader('ราคา/หน่วย'),
                    tableHeader('จำนวนเงิน (บาท)'),
                  ],
                ),
                ...items.asMap().entries.map((entry) {
                  final idx = entry.key + 1;
                  final item = entry.value;
                  final unitPrice = item.price.toDouble();
                  final lineTotal = (item.price * item.quantity).toDouble() -
                      item.discount.toDouble();
                  return pw.TableRow(
                    children: [
                      tableCell('$idx', align: pw.TextAlign.center),
                      tableCell(item.productName),
                      tableCell(qtyFmt.format(item.quantity.toDouble()),
                          align: pw.TextAlign.center),
                      tableCell(numFmt.format(unitPrice),
                          align: pw.TextAlign.right),
                      tableCell(numFmt.format(lineTotal),
                          align: pw.TextAlign.right),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 10),

            // 4. สรุปมูลค่า + VAT 7% + ตัวอักษรไทย
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 6,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        width: double.infinity,
                        padding: const pw.EdgeInsets.all(8),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.grey100,
                          border: pw.Border.all(color: PdfColors.grey400),
                        ),
                        child: pw.Text(
                          'ตัวอักษร: ($bahtText)',
                          style: style('bold'),
                        ),
                      ),
                      if (remark != null && remark.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 6),
                        pw.Text('หมายเหตุ: ${remark.trim()}',
                            style: style('small')),
                      ],
                    ],
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  flex: 4,
                  child: pw.Table(
                    border: pw.TableBorder.all(
                        color: PdfColors.grey500, width: 0.6),
                    children: [
                      if (discount > 0)
                        _sumRow('ส่วนลดรวม:', '-${numFmt.format(discount)}'),
                      _sumRow('รวมมูลค่าก่อนภาษี:', numFmt.format(netBeforeVat)),
                      _sumRow(
                          'ภาษีมูลค่าเพิ่ม (VAT ${vatRate.toStringAsFixed(0)}%):',
                          numFmt.format(vatAmount)),
                      _sumRow('จำนวนเงินรวมทั้งสิ้น:', numFmt.format(finalTotal),
                          bold: true, bg: PdfColors.grey200),
                    ],
                  ),
                ),
              ],
            ),

            pw.SizedBox(height: 28),

            // 5. ช่องลงนามคู่ (ผู้อนุมัติสั่งซื้อ / ผู้เสนอราคา)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Column(
                  children: [
                    pw.Text(
                        'ลงชื่อ ....................................................... ผู้อนุมัติสั่งซื้อ',
                        style: style('body')),
                    pw.SizedBox(height: 4),
                    pw.Text(
                        '(.......................................................)',
                        style: style('small')),
                    pw.Text('ตำแหน่ง .................................................',
                        style: style('small')),
                    pw.Text('วันที่ ........../........../..........',
                        style: style('small')),
                  ],
                ),
                pw.Column(
                  children: [
                    pw.Text(
                        'ลงชื่อ ....................................................... ผู้เสนอราคา',
                        style: style('body')),
                    pw.SizedBox(height: 4),
                    pw.Text('($proposerName)', style: style('small')),
                    pw.Text('ในนาม $shopName', style: style('small')),
                    pw.Text('วันที่ ${dateFmt.format(issueDate)}',
                        style: style('small')),
                  ],
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  pw.TableRow _sumRow(String label, String val,
      {bool bold = false, PdfColor? bg}) {
    return pw.TableRow(
      decoration: bg != null ? pw.BoxDecoration(color: bg) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(label, style: bold ? style('bold') : style('body')),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            val,
            style: bold ? style('bold') : style('body'),
            textAlign: pw.TextAlign.right,
          ),
        ),
      ],
    );
  }
}
