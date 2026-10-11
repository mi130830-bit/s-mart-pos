import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../models/stock_claim_model.dart';
import '../../services/settings_service.dart';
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
    final shopName = storeName ?? SettingsService().shopName;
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
    final shopName = storeName ?? SettingsService().shopName;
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
