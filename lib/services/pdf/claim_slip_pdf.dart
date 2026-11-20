import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../models/stock_claim_model.dart';
import '../../services/settings_service.dart';
import '../shop_info_service.dart';
import 'pdf_helper.dart';

class ClaimSlipPdf {
  /// สร้าง PDF ใบรับเคลมสินค้า / สติกเกอร์แปะตัวเครื่องสำหรับเครื่องพิมพ์ความร้อน (Thermal 80mm / 58mm)
  static Future<Uint8List> generateClaimSlip({
    required StockClaim claim,
    required PdfPageFormat pageFormat,
    String? storeName,
    String? cashierName,
  }) async {
    final font = await PdfHelper.getFontRegular();
    final fontBold = await PdfHelper.getFontBold();

    final is80mm = pageFormat.width < 270;
    final double bodySize = is80mm ? 8.5 : 10.0;
    final double headerSize = is80mm ? 10.0 : 12.0;
    final double titleSize = is80mm ? 13.0 : 16.0;

    final doc = pw.Document();
    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = storeName ??
        (shopInfo.name.isNotEmpty ? shopInfo.name : SettingsService().shopName);
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              // 1. หัวเรื่อง
              pw.Text(
                shopName,
                style: pw.TextStyle(font: fontBold, fontSize: headerSize),
                textAlign: pw.TextAlign.center,
              ),
              if (shopInfo.address.isNotEmpty)
                pw.Text(
                  shopInfo.address,
                  style: pw.TextStyle(font: font, fontSize: bodySize - 1.5, color: PdfColors.grey700),
                  textAlign: pw.TextAlign.center,
                ),
              if (shopInfo.taxId.isNotEmpty)
                pw.Text(
                  'เลขประจำตัวผู้เสียภาษี: ${shopInfo.taxId}',
                  style: pw.TextStyle(font: font, fontSize: bodySize - 1.5),
                  textAlign: pw.TextAlign.center,
                ),
              pw.SizedBox(height: 4),
              pw.Text(
                'ใบรับเคลมสินค้า / ส่งโรงงาน',
                style: pw.TextStyle(font: fontBold, fontSize: titleSize),
                textAlign: pw.TextAlign.center,
              ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 1, borderStyle: pw.BorderStyle.dashed),

              // 2. เลขที่และบาร์โค้ด
              pw.SizedBox(height: 4),
              pw.BarcodeWidget(
                barcode: pw.Barcode.code128(),
                data: claim.claimNo,
                width: is80mm ? 160 : 200,
                height: 45,
                drawText: true,
                textStyle: pw.TextStyle(font: font, fontSize: 8),
              ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 0.5, borderStyle: pw.BorderStyle.dashed),

              // 3. ข้อมูลวันเวลาและผู้รับ
              pw.SizedBox(height: 4),
              _buildRow('วันที่บันทึก:', dateFormat.format(claim.createdAt), font, bodySize),
              _buildRow('ผู้ทำรายการ:', claim.createdByName ?? cashierName ?? 'แคชเชียร์', font, bodySize),
              _buildRow('สถานะ:', claim.status.label, font, bodySize),
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.5, borderStyle: pw.BorderStyle.dashed),

              // 4. ข้อมูลสินค้า
              pw.SizedBox(height: 4),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  'รายการสินค้า:',
                  style: pw.TextStyle(font: fontBold, fontSize: bodySize),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  claim.productName,
                  style: pw.TextStyle(font: fontBold, fontSize: bodySize + 0.5),
                ),
              ),
              pw.SizedBox(height: 4),
              _buildRow('จำนวน:', '${claim.quantity.toStringAsFixed(0)} ${claim.unit}', font, bodySize),
              if (claim.serialNumber != null && claim.serialNumber!.isNotEmpty)
                _buildRow('Serial No.:', claim.serialNumber!, fontBold, bodySize),
              if (claim.supplierName != null && claim.supplierName!.isNotEmpty)
                _buildRow('ซัพพลายเออร์:', claim.supplierName!, font, bodySize),
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.5, borderStyle: pw.BorderStyle.dashed),

              // 5. สาเหตุและอาการ
              pw.SizedBox(height: 4),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  'สาเหตุ/อาการชำรุด:',
                  style: pw.TextStyle(font: fontBold, fontSize: bodySize),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  claim.reason,
                  style: pw.TextStyle(font: font, fontSize: bodySize),
                ),
              ),

              pw.SizedBox(height: 8),
              pw.Divider(thickness: 1, borderStyle: pw.BorderStyle.dashed),

              // 6. ส่วนลงชื่อ
              pw.SizedBox(height: 16),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    children: [
                      pw.Container(width: 80, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 3),
                      pw.Text('ผู้ส่งของ/ผู้แจ้ง', style: pw.TextStyle(font: font, fontSize: bodySize - 1.5)),
                    ],
                  ),
                  pw.Column(
                    children: [
                      pw.Container(width: 80, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 3),
                      pw.Text('ผู้รับของ/เซลส์', style: pw.TextStyle(font: font, fontSize: bodySize - 1.5)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                '** กรุณาเก็บใบรับเคลมนี้ไว้เป็นหลักฐาน **',
                style: pw.TextStyle(font: font, fontSize: bodySize - 1.5, color: PdfColors.grey700),
                textAlign: pw.TextAlign.center,
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// สร้างใบตัดสต็อกพิเศษ (เบิกใช้เอง / ชำรุดเสียหาย)
  static Future<Uint8List> generateWriteOffSlip({
    required String title,
    required String productName,
    required double quantity,
    required String unit,
    required String reason,
    required String staffName,
    required PdfPageFormat pageFormat,
    String? storeName,
  }) async {
    final font = await PdfHelper.getFontRegular();
    final fontBold = await PdfHelper.getFontBold();

    final is80mm = pageFormat.width < 270;
    final double bodySize = is80mm ? 8.5 : 10.0;
    final double headerSize = is80mm ? 10.0 : 12.0;
    final double titleSize = is80mm ? 13.0 : 16.0;

    final doc = pw.Document();
    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = storeName ??
        (shopInfo.name.isNotEmpty ? shopInfo.name : SettingsService().shopName);
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(
                shopName,
                style: pw.TextStyle(font: fontBold, fontSize: headerSize),
                textAlign: pw.TextAlign.center,
              ),
              if (shopInfo.address.isNotEmpty)
                pw.Text(
                  shopInfo.address,
                  style: pw.TextStyle(font: font, fontSize: bodySize - 1.5, color: PdfColors.grey700),
                  textAlign: pw.TextAlign.center,
                ),
              if (shopInfo.taxId.isNotEmpty)
                pw.Text(
                  'เลขประจำตัวผู้เสียภาษี: ${shopInfo.taxId}',
                  style: pw.TextStyle(font: font, fontSize: bodySize - 1.5),
                  textAlign: pw.TextAlign.center,
                ),
              pw.SizedBox(height: 4),
              pw.Text(
                title,
                style: pw.TextStyle(font: fontBold, fontSize: titleSize),
                textAlign: pw.TextAlign.center,
              ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 1, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              _buildRow('วันที่บันทึก:', dateFormat.format(DateTime.now()), font, bodySize),
              _buildRow('ผู้ทำรายการ:', staffName, font, bodySize),
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.5, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 4),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  'รายการสินค้า:',
                  style: pw.TextStyle(font: fontBold, fontSize: bodySize),
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Text(
                  productName,
                  style: pw.TextStyle(font: fontBold, fontSize: bodySize + 0.5),
                ),
              ),
              pw.SizedBox(height: 4),
              _buildRow('จำนวนตัดออก:', '-${quantity.toStringAsFixed(0)} $unit', fontBold, bodySize),
              _buildRow('เหตุผล/จุดใช้งาน:', reason, font, bodySize),
              pw.SizedBox(height: 12),
              pw.Divider(thickness: 1, borderStyle: pw.BorderStyle.dashed),
              pw.SizedBox(height: 16),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.Column(
                    children: [
                      pw.Container(width: 100, height: 1, color: PdfColors.black),
                      pw.SizedBox(height: 3),
                      pw.Text('ผู้มีอำนาจอนุมัติ', style: pw.TextStyle(font: font, fontSize: bodySize - 1.5)),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// สร้างฟอร์มมาตรฐาน A4 ใบรับเคลม / ใบส่งเคลมซัพพลายเออร์ (สำหรับแนบกล่อง & แฟ้มบัญชี)
  static Future<Uint8List> generateClaimA4({
    required StockClaim claim,
    String? storeName,
    String? cashierName,
  }) async {
    final font = await PdfHelper.getFontRegular();
    final fontBold = await PdfHelper.getFontBold();
    final shopInfo = await ShopInfoService().getShopInfo();
    final shopName = storeName ??
        (shopInfo.name.isNotEmpty
            ? shopInfo.name
            : 'บริษัท ส.บริการ ท่าข้าม จำกัด');
    final shopAddress = shopInfo.address.isNotEmpty
        ? shopInfo.address
        : '923/1 หมู่ที่ 1 ถนนชมฐีรเวช ตำบลท่าข้าม อำเภอชนแดน จังหวัดเพชรบูรณ์ 67150';
    final shopTaxId = shopInfo.taxId.isNotEmpty ? shopInfo.taxId : '0675569002388';
    final dateFmt = DateFormat('dd/MM/yyyy HH:mm');

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  flex: 3,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('$shopName (สำนักงานใหญ่)',
                          style: pw.TextStyle(font: fontBold, fontSize: 14)),
                      pw.SizedBox(height: 2),
                      pw.Text(shopAddress,
                          style: pw.TextStyle(font: font, fontSize: 10)),
                      pw.Text('เลขประจำตัวผู้เสียภาษีอากร: $shopTaxId',
                          style: pw.TextStyle(font: fontBold, fontSize: 10)),
                      if (shopInfo.phone.isNotEmpty)
                        pw.Text('โทร: ${shopInfo.phone}',
                            style: pw.TextStyle(font: font, fontSize: 10)),
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  flex: 2,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('ใบรับเคลม / ส่งเคลมสินค้า',
                          style: pw.TextStyle(font: fontBold, fontSize: 15)),
                      pw.Text('CLAIM / RMA FORM',
                          style: pw.TextStyle(
                              font: fontBold,
                              fontSize: 10,
                              color: PdfColors.grey700)),
                      pw.SizedBox(height: 6),
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.code128(),
                        data: claim.claimNo,
                        width: 150,
                        height: 36,
                        drawText: true,
                        textStyle: pw.TextStyle(font: font, fontSize: 8),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Divider(thickness: 1, color: PdfColors.grey700),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400, width: 0.7),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                children: [
                  _a4MetaRow('เลขที่ใบเคลม:', claim.claimNo, 'วันที่บันทึก:',
                      dateFmt.format(claim.createdAt), font, fontBold),
                  _a4MetaRow(
                      'ซัพพลายเออร์ / ผู้จำหน่าย:',
                      (claim.supplierName?.isNotEmpty ?? false)
                          ? claim.supplierName!
                          : '-',
                      'สถานะ:',
                      claim.status.label,
                      font,
                      fontBold),
                  _a4MetaRow(
                      'ผู้ทำรายการ:',
                      claim.createdByName ?? cashierName ?? 'แคชเชียร์',
                      'รหัสสินค้า (ID):',
                      claim.productId > 0 ? '${claim.productId}' : '-',
                      font,
                      fontBold),
                ],
              ),
            ),
            pw.SizedBox(height: 14),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.7),
              columnWidths: const {
                0: pw.FlexColumnWidth(0.7),
                1: pw.FlexColumnWidth(2.8),
                2: pw.FlexColumnWidth(1.6),
                3: pw.FlexColumnWidth(1.0),
                4: pw.FlexColumnWidth(2.4),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    _a4Cell('ลำดับ', fontBold, align: pw.TextAlign.center),
                    _a4Cell('รายการสินค้า', fontBold),
                    _a4Cell('Serial No.', fontBold),
                    _a4Cell('จำนวน', fontBold, align: pw.TextAlign.right),
                    _a4Cell('สาเหตุ / อาการชำรุด', fontBold),
                  ],
                ),
                pw.TableRow(
                  children: [
                    _a4Cell('1', font, align: pw.TextAlign.center),
                    _a4Cell(claim.productName, fontBold),
                    _a4Cell(
                        (claim.serialNumber?.isNotEmpty ?? false)
                            ? claim.serialNumber!
                            : '-',
                        font),
                    _a4Cell(
                        '${claim.quantity.toStringAsFixed(0)} ${claim.unit}',
                        font,
                        align: pw.TextAlign.right),
                    _a4Cell(claim.reason, font),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 12),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Text(
                'หมายเหตุทางบัญชี: เอกสารฉบับนี้ใช้แนบกล่องส่งเคลมสินค้า และเป็นหลักฐานประกอบการติดตามใบลดหนี้ (Credit Note) หรือสินค้าทดแทนจากผู้จำหน่าย',
                style: pw.TextStyle(font: font, fontSize: 9.5),
              ),
            ),
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _a4SignBox('ผู้ส่งของ / ผู้แจ้งเคลม', font),
                _a4SignBox('ผู้รับของ / พนักงานขาย', font),
                _a4SignBox('ผู้อนุมัติ / ผู้ตรวจสอบ', font),
              ],
            ),
            pw.SizedBox(height: 8),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static pw.Widget _a4MetaRow(String l1, String v1, String l2, String v2,
      pw.Font font, pw.Font fontBold) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        children: [
          pw.Expanded(
            child: pw.Row(children: [
              pw.Text('$l1 ', style: pw.TextStyle(font: fontBold, fontSize: 10)),
              pw.Expanded(
                  child: pw.Text(v1, style: pw.TextStyle(font: font, fontSize: 10))),
            ]),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Row(children: [
              pw.Text('$l2 ', style: pw.TextStyle(font: fontBold, fontSize: 10)),
              pw.Expanded(
                  child: pw.Text(v2, style: pw.TextStyle(font: font, fontSize: 10))),
            ]),
          ),
        ],
      ),
    );
  }

  static pw.Widget _a4Cell(String text, pw.Font font,
      {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(text,
          style: pw.TextStyle(font: font, fontSize: 10), textAlign: align),
    );
  }

  static pw.Widget _a4SignBox(String title, pw.Font font) {
    return pw.Column(
      children: [
        pw.Container(width: 130, height: 1, color: PdfColors.black),
        pw.SizedBox(height: 4),
        pw.Text(title, style: pw.TextStyle(font: font, fontSize: 9.5)),
        pw.SizedBox(height: 2),
        pw.Text('วันที่ ......./......./.............',
            style: pw.TextStyle(
                font: font, fontSize: 8.5, color: PdfColors.grey700)),
      ],
    );
  }

  static pw.Widget _buildRow(String label, String value, pw.Font font, double size) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(font: font, fontSize: size, color: PdfColors.grey700)),
          pw.Text(value, style: pw.TextStyle(font: font, fontSize: size)),
        ],
      ),
    );
  }
}
