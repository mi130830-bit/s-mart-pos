import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/billing_note.dart';
import '../../models/customer.dart';
import '../../repositories/customer_repository.dart';
import '../shop_info_service.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_template.dart';

/// ตัวสร้างไฟล์ PDF ใบวางบิล / ใบแจ้งหนี้ (BILLING NOTE / INVOICE SUMMARY)
/// มาตรฐานกรมสรรพากรและระเบียบการเบิกจ่ายหน่วยงานราชการ/อบต./บริษัท
class BillingNotePdfGenerator extends PdfTemplate {
  Future<Uint8List> generate({
    required BillingNote note,
    required List<Map<String, dynamic>> items,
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

    // ดึงข้อมูลลูกค้าเต็ม (ที่อยู่, เลขผู้เสียภาษี 13 หลัก, โทรศัพท์)
    Customer? customer;
    if (note.customerId > 0) {
      try {
        customer = await CustomerRepository()
            .getCustomerById(note.customerId)
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    }

    final customerName = (note.customerName?.trim().isNotEmpty == true)
        ? note.customerName!.trim()
        : (customer?.name.isNotEmpty == true ? customer!.name : '-');
    final customerAddress = (customer?.address?.trim().isNotEmpty == true)
        ? customer!.address!.trim()
        : '-';
    final customerTaxId = (customer?.taxId?.trim().isNotEmpty == true)
        ? customer!.taxId!.trim()
        : ((customer?.nationalId?.trim().isNotEmpty == true)
            ? customer!.nationalId!.trim()
            : '-');
    final customerPhone = (customer?.phone?.trim().isNotEmpty == true)
        ? customer!.phone!.trim()
        : '-';

    final dateFmt = DateFormat('dd/MM/yyyy');
    final numFmt = NumberFormat('#,##0.00');
    final double netPayableAmount =
        note.status == 'PAID' ? note.totalAmount : note.effectiveRemaining;
    final double alreadyPaidAmount =
        note.status == 'PAID' ? 0.0 : note.effectivePaid;
    final bool hasPartialOffset =
        note.status != 'PAID' && alreadyPaidAmount > 0.01;
    final bahtText = ThaiBahtText.format(netPayableAmount);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context context) {
          return <pw.Widget>[
            // 1. หัวเอกสาร (ข้อมูลผู้ขาย + เลขที่ใบวางบิล)
            buildHeader(
              'ใบวางบิล / ใบแจ้งหนี้',
              'BILLING NOTE / INVOICE SUMMARY',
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
                pw.Text('เลขที่เอกสาร: ${note.documentNo}',
                    style: style('bold')),
                pw.Text('วันที่ออกเอกสาร: ${dateFmt.format(note.issueDate)}',
                    style: style('body')),
                pw.Text('วันครบกำหนดชำระ: ${dateFmt.format(note.dueDate)}',
                    style: style('bold', color: PdfColors.red800)),
              ],
            ),

            // 2. กรอบข้อมูลผู้ซื้อ / หน่วยงานที่รับวางบิล
            pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 10),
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
                        pw.Row(children: [
                          pw.Text('นามผู้ซื้อ / หน่วยงาน: ',
                              style: style('bold')),
                          pw.Expanded(
                              child:
                                  pw.Text(customerName, style: style('bold'))),
                        ]),
                        pw.SizedBox(height: 3),
                        pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('ที่อยู่: ', style: style('bold')),
                            pw.Expanded(
                                child: pw.Text(customerAddress,
                                    style: style('body'))),
                          ],
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 12),
                  pw.Expanded(
                    flex: 4,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('เลขประจำตัวผู้เสียภาษี: $customerTaxId',
                            style: style('body')),
                        pw.SizedBox(height: 3),
                        pw.Text('โทรศัพท์: $customerPhone',
                            style: style('body')),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            pw.Text(
              'ขอส่งรายการใบกำกับภาษี / ใบส่งของ เพื่อวางบิลเรียกเก็บเงินตามรายการดังต่อไปนี้:',
              style: style('small'),
            ),
            pw.SizedBox(height: 6),

            // 3. ตารางรายการใบกำกับภาษี/บิล (6 ช่องมาตรฐาน)
            _buildItemsTable(items, note, dateFmt, numFmt),
            pw.SizedBox(height: 10),

            // 4. ยอดรวมสุทธิ + ตัวอักษรภาษาไทย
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
                          'จำนวนเงินรวมทั้งสิ้น (ตัวอักษร): ($bahtText)',
                          style: style('bold'),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        'หมายเหตุ: ${note.note?.trim().isNotEmpty == true ? note.note!.trim() : "กรุณาตรวจสอบรายการเอกสารและชำระเงินภายในกำหนด"}',
                        style: style('small', color: PdfColors.grey800),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Expanded(
                  flex: 4,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey200,
                      border: pw.Border.all(color: PdfColors.grey600),
                    ),
                    child: hasPartialOffset
                        ? pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                            children: [
                              pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text('รวมยอดตามใบวางบิลเดิม',
                                      style: style('small')),
                                  pw.Text('${numFmt.format(note.totalAmount)} บาท',
                                      style: style('body')),
                                ],
                              ),
                              pw.SizedBox(height: 2),
                              pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text('หัก ชำระแล้ว/ลดหนี้ระหว่างรอบ',
                                      style: style('small',
                                          color: PdfColors.green800)),
                                  pw.Text(
                                      '-${numFmt.format(alreadyPaidAmount)} บาท',
                                      style: style('bold',
                                          color: PdfColors.green800)),
                                ],
                              ),
                              pw.Divider(color: PdfColors.grey600, height: 6),
                              pw.Row(
                                mainAxisAlignment:
                                    pw.MainAxisAlignment.spaceBetween,
                                children: [
                                  pw.Text('รวมจำนวนเงินที่ต้องชำระสุทธิ',
                                      style: style('h3')),
                                  pw.Text(
                                      '${numFmt.format(netPayableAmount)} บาท',
                                      style: style('h3')),
                                ],
                              ),
                            ],
                          )
                        : pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text('รวมจำนวนเงินทั้งสิ้น',
                                  style: style('h3')),
                              pw.Text('${numFmt.format(netPayableAmount)} บาท',
                                  style: style('h3')),
                            ],
                          ),
                  ),
                ),
              ],
            ),

            pw.SizedBox(height: 28),

            // 5. ช่องลงนามมาตรฐาน (ผู้รับวางบิล + วันนัดชำระเงิน / ผู้วางบิล)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Column(
                  children: [
                    pw.Text(
                        'ลงชื่อ ....................................................... ผู้รับวางบิล',
                        style: style('body')),
                    pw.SizedBox(height: 4),
                    pw.Text(
                        '(.......................................................)',
                        style: style('small')),
                    pw.Text('วันที่รับวางบิล ........../........../..........',
                        style: style('small')),
                    pw.Text(
                        'นัดชำระวันที่   ${dateFmt.format(note.dueDate)}',
                        style: style('bold')),
                  ],
                ),
                pw.Column(
                  children: [
                    pw.Text(
                        'ลงชื่อ ....................................................... ผู้วางบิล',
                        style: style('body')),
                    pw.SizedBox(height: 4),
                    pw.Text(
                        '(.......................................................)',
                        style: style('small')),
                    pw.Text('ในนาม $shopName', style: style('small')),
                    pw.Text('วันที่ ${dateFmt.format(note.issueDate)}',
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

  pw.Widget _buildItemsTable(
    List<Map<String, dynamic>> items,
    BillingNote note,
    DateFormat dateFmt,
    NumberFormat numFmt,
  ) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
      columnWidths: {
        0: const pw.FixedColumnWidth(32), // ลำดับ
        1: const pw.FlexColumnWidth(2.2), // เลขที่เอกสาร/รายการ
        2: const pw.FixedColumnWidth(72), // วันที่เอกสาร
        3: const pw.FixedColumnWidth(72), // ครบกำหนด
        4: const pw.FixedColumnWidth(88), // จำนวนเงิน
        5: const pw.FlexColumnWidth(1.4), // หมายเหตุ
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            tableHeader('ลำดับ'),
            tableHeader('เลขที่ใบกำกับภาษี / รายการบิล'),
            tableHeader('วันที่เอกสาร'),
            tableHeader('ครบกำหนด'),
            tableHeader('จำนวนเงิน (บาท)'),
            tableHeader('หมายเหตุ'),
          ],
        ),
        ...items.asMap().entries.map((entry) {
          final index = entry.key + 1;
          final item = entry.value;
          final desc = item['description']?.toString() ??
              'บิลเลขที่ #${item['orderId'] ?? "-"}';
          final docDateRaw = item['orderDate'] ?? item['createdAt'];
          final docDate = docDateRaw != null
              ? (DateTime.tryParse(docDateRaw.toString()) ?? note.issueDate)
              : note.issueDate;
          final amount = double.tryParse(item['amount'].toString()) ?? 0.0;
          final billedAmt = double.tryParse(
                  (item['billedAmount'] ?? item['amount']).toString()) ??
              amount;
          final paidAmt =
              double.tryParse(item['paidAmount']?.toString() ?? '') ?? 0.0;
          String itemNote = item['note']?.toString() ?? '-';
          if (note.status != 'PAID' && paidAmt > 0.01) {
            final offsetText =
                'ยอดเต็ม ${numFmt.format(billedAmt)} (ชำระแล้ว ${numFmt.format(paidAmt)})';
            itemNote = (itemNote == '-' || itemNote.trim().isEmpty)
                ? offsetText
                : '$itemNote ($offsetText)';
          }

          return pw.TableRow(
            children: [
              tableCell('$index', align: pw.TextAlign.center),
              tableCell(desc),
              tableCell(dateFmt.format(docDate), align: pw.TextAlign.center),
              tableCell(dateFmt.format(note.dueDate),
                  align: pw.TextAlign.center),
              tableCell(numFmt.format(amount), align: pw.TextAlign.right),
              tableCell(itemNote),
            ],
          );
        }),
      ],
    );
  }
}
