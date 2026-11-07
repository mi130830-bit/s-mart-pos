import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../models/order_item.dart';
import '../../models/customer.dart';
import '../../models/payment_record.dart';
import '../../models/shop_info.dart';
import 'pdf_helper.dart';

class ThermalReceiptPdf {
  static Future<Uint8List> generate({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    required double discount,
    required double grandTotal,
    required double received,
    required double change,
    List<PaymentRecord>? payments,
    Customer? customer,
    required PdfPageFormat pageFormat,
    required ShopInfo shopInfo,
    String? cashierName, // ✅ รับข้อมูลพนักงานเก็บเงิน
    String? remark, // ✅ หมายเหตุเพิ่มเติม
    Uint8List? shopLogoBytes,
    bool showLineOa = false,
    String? lineOaUrl,
    String? lineOaId,
    Uint8List? lineOaQrBytes,
    String billEntity = 'COMPANY',
    String? customBillNo,
  }) async {
    // 1. เตรียม Font และ Logo
    final font = await PdfHelper.getFontRegular();
    final fontBold = await PdfHelper.getFontBold();
    final logo = shopLogoBytes != null ? pw.MemoryImage(shopLogoBytes) : null;
    final moneyFmt = NumberFormat('#,##0.00');
    final isCreditReturn = grandTotal < 0 && (payments?.any((p) =>
        p.method.toUpperCase() == 'CREDIT' || p.method == 'เงินเชื่อ') ?? false);

    // 2. ตรวจสอบขนาดกระดาษ
    final is80mm = pageFormat.width < 270;

    // 3. ปรับขนาดตัวอักษร
    final double bodySize = is80mm ? 8.5 : 11.0; // เล็กลงนิดนึงตามคำขอ
    final double headerSize = is80mm ? 9.5 : 13.0;
    final double titleSize = is80mm ? 12.0 : 19.0;

    // 4. ตั้งค่าหัวกระดาษ
    final bool isPersonalCashBill = billEntity == 'PERSONAL_OLD';
    String docTitle = isPersonalCashBill
        ? "บิลเงินสด / ใบรับเงิน"
        : (is80mm
            ? "ใบเสร็จรับเงินอย่างย่อ"
            : "ใบเสร็จรับเงิน / ใบกำกับภาษีอย่างย่อ");

    String storeName = isPersonalCashBill ? "" : shopInfo.name;
    String address = isPersonalCashBill ? "" : shopInfo.address;
    String phone = isPersonalCashBill ? "" : shopInfo.phone;
    String taxId = isPersonalCashBill ? "" : shopInfo.taxId;
    String footer = shopInfo.footer;

    if (is80mm && !isPersonalCashBill) {
      if (shopInfo.shortName.isNotEmpty) {
        storeName = shopInfo.shortName;
      }
      if (shopInfo.shortAddress.isNotEmpty) {
        address = shopInfo.shortAddress;
      }
    }

    // Prepare totals and discounts
    final double totalPurchases = items
        .where((i) => i.quantity > Decimal.zero)
        .fold<Decimal>(Decimal.zero, (sum, i) => sum + (i.price * i.quantity))
        .toDouble();
    final double totalReturns = items
        .where((i) => i.quantity < Decimal.zero)
        .fold<Decimal>(Decimal.zero, (sum, i) => sum + i.total.abs())
        .toDouble();
    final double calculatedTotal = items
        .fold<Decimal>(Decimal.zero, (sum, i) => sum + (i.price * i.quantity))
        .toDouble();
    final double totalLineDiscount = items
        .fold<Decimal>(Decimal.zero, (sum, i) => sum + i.discount)
        .toDouble();
    final double totalDiscount = discount + totalLineDiscount;

    // เตรียมวันที่และเวลา
    final now = DateTime.now();
    // คำนวณปี พ.ศ.
    final dateParts = DateFormat('dd/MM/yyyy').format(now).split('/');
    final dateThai =
        '${int.parse(dateParts[0])} ${_thaiMonth(dateParts[1])} ${int.parse(dateParts[2]) + 543}'; // รูปแบบ: 6 ม.ค. 2569
    final timeStr = DateFormat('HH:mm:ss').format(now);

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: font,
        bold: fontBold,
      ),
    );

    final cleanPdfRemark = remark
        ?.replaceAll(RegExp(r'\[ESP32.*?\]', caseSensitive: false), '')
        .trim();

    pdf.addPage(
      pw.Page(
        // ✅ พื้นหลังขาวเสมอ ป้องกัน transparent บนพื้นหลังมืดใน Line
        pageTheme: pw.PageTheme(
          pageFormat: pageFormat,
          margin: is80mm ? pw.EdgeInsets.zero : const pw.EdgeInsets.all(20),
          theme: pw.ThemeData.withFont(base: font, bold: fontBold),
          buildBackground: (context) => pw.Container(color: PdfColors.white),
        ),
        build: (pw.Context context) {
          double? containerWidth;
          if (!is80mm) {
            containerWidth = (pageFormat.width > 400) ? 400 : pageFormat.width;
          }

          return pw.Center(
            child: pw.Container(
              width: containerWidth,
              padding: const pw.EdgeInsets.all(0),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  // --- HEADER REORDERED ---

                  // 1. Logo (ซ่อนโลโก้บริษัทเมื่อเป็นบิลเงินสด กอง B)
                  if (logo != null && !isPersonalCashBill)
                    pw.Container(
                      height: is80mm ? 60 : 80,
                      width: is80mm ? 60 : 80,
                      margin: const pw.EdgeInsets.only(bottom: 2),
                      child: pw.Image(logo, fit: pw.BoxFit.contain),
                    ),

                  // 2. Document Title (Top per user request)
                  pw.Text(docTitle,
                      style: pw.TextStyle(font: fontBold, fontSize: titleSize),
                      textAlign: pw.TextAlign.center),
                  pw.SizedBox(height: 2),

                  // 3. Shop Name
                  if (storeName.isNotEmpty)
                    pw.Text(
                      storeName,
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: headerSize + 2,
                      ),
                      textAlign: pw.TextAlign.center,
                    ),

                  // 4. Address Details
                  if (address.isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 0),
                      child: pw.Text(
                        address,
                        style: pw.TextStyle(font: font, fontSize: bodySize),
                        textAlign: pw.TextAlign.center,
                      ),
                    ),

                  // 5. Phone
                  if (phone.isNotEmpty || taxId.isNotEmpty)
                    pw.Text(
                        [
                          if (phone.isNotEmpty) 'โทร $phone',
                          // if (taxId.isNotEmpty) 'Tax: $taxId'
                        ].join(', '),
                        style: pw.TextStyle(font: font, fontSize: bodySize),
                        textAlign: pw.TextAlign.center),

                  pw.SizedBox(height: 4),
                  pw.Divider(thickness: 1), // Solid Line

                  // --- CUSTOMER INFO ---
                  if (customer != null) ...[
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.only(bottom: 2),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('ชื่อลูกค้า :  ${customer.name}',
                              style: pw.TextStyle(
                                  font: font,
                                  fontSize: bodySize)), // font normal per image

                          // ✅ Customer Address (Shipping first, then billing)
                          if ((customer.shippingAddress ??
                                  customer.address ??
                                  '')
                              .isNotEmpty)
                            pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text('ที่อยู่ลูกค้า :  ',
                                      style: pw.TextStyle(
                                          font: font, fontSize: bodySize)),
                                  pw.Expanded(
                                      child: pw.Text(
                                          customer.shippingAddress ??
                                              customer.address ??
                                              '-',
                                          style: pw.TextStyle(
                                              font: font, fontSize: bodySize))),
                                ]),

                          if ((customer.phone ?? '').isNotEmpty)
                            pw.Text('เบอร์โทรศัพท์ :  ${customer.phone}',
                                style: pw.TextStyle(
                                    font: font, fontSize: bodySize)),
                        ],
                      ),
                    ),
                  ],

                  pw.Divider(thickness: 1), // Solid Line

                  // --- META DATA (Refactored Layout) ---
                  pw.Container(
                    width: double.infinity,
                    child: pw.Column(
                      children: [
                        // Line 1: Bill No | Cashier
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                                'เลขที่บิล: ${customBillNo ?? (isPersonalCashBill ? 'CS-${orderId.toString().padLeft(6, '0')}' : orderId.toString().padLeft(9, '0'))}',
                                style: pw.TextStyle(
                                    font: font, fontSize: bodySize)),
                            if (cashierName != null)
                              pw.Text('Cashier : $cashierName',
                                  style: pw.TextStyle(
                                      font: font, fontSize: bodySize)),
                          ],
                        ),

                        // Line 2: Date | Time
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text('วันที่ :  $dateThai',
                                style: pw.TextStyle(
                                    font: font, fontSize: bodySize)),
                            pw.Text('เวลา :  $timeStr',
                                style: pw.TextStyle(
                                    font: font, fontSize: bodySize)),
                          ],
                        ),
                      ],
                    ),
                  ),

                  pw.SizedBox(height: 5),
                  pw.Container(
                      height: 0.5,
                      color: PdfColors
                          .black), // เส้นแบ่ง (ใช้ Container แทน Divider เพื่อควบคุมได้ดีกว่า)

                  // 5. รายการสินค้า (ตาราง)
                  pw.Table(
                    columnWidths: {
                      0: const pw.FlexColumnWidth(4),
                      1: const pw.FlexColumnWidth(0.8),
                      2: const pw.FlexColumnWidth(1.1),
                      3: const pw.FlexColumnWidth(1.2),
                    },
                    children: [
                      // Header
                      pw.TableRow(
                        children: [
                          _buildCell('รายการ', fontBold, headerSize,
                              align: pw.TextAlign.left),
                          _buildCell('จน.', fontBold, headerSize,
                              align: pw.TextAlign.center),
                          _buildCell('ราคา', fontBold, headerSize,
                              align: pw.TextAlign.right),
                          _buildCell('รวม', fontBold, headerSize,
                              align: pw.TextAlign.right),
                        ],
                      ),
                      // Divider under header
                      pw.TableRow(children: [
                        pw.SizedBox(height: 2),
                        pw.SizedBox(height: 2),
                        pw.SizedBox(height: 2),
                        pw.SizedBox(height: 2)
                      ]),

                      // Rows (ตัวหนา)
                      ...items.map((e) => pw.TableRow(
                            children: [
                              pw.Padding(
                                padding:
                                    const pw.EdgeInsets.symmetric(vertical: 1),
                                child: pw.Column(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.start,
                                  children: [
                                    pw.Text(
                                        e.quantity < Decimal.zero
                                            ? '[คืน] ${e.productName}'
                                            : e.productName,
                                        style: pw.TextStyle(
                                            font: fontBold,
                                            fontSize: bodySize)),
                                    if (e.originalOrderNumber != null || e.originalOrderId != null)
                                      pw.Text(
                                          '(อ้างอิง #${e.originalOrderNumber ?? e.originalOrderId})',
                                          style: pw.TextStyle(
                                              font: font,
                                              fontSize: bodySize - 2,
                                              color: PdfColors.grey700)),
                                    if (e.returnReason != null && e.returnReason!.isNotEmpty)
                                      pw.Text(
                                          'เหตุผล: ${e.returnReason}',
                                          style: pw.TextStyle(
                                              font: font,
                                              fontSize: bodySize - 2,
                                              color: PdfColors.grey700)),
                                    if (e.comment.isNotEmpty)
                                      pw.Text('(${e.comment})',
                                          style: pw.TextStyle(
                                              font: font,
                                              fontSize: bodySize - 2,
                                              color: PdfColors.grey700)),
                                  ],
                                ),
                              ),
                              _buildCell(
                                  (e.quantity ==
                                          e.quantity.toBigInt().toDecimal())
                                      ? e.quantity.toBigInt().toString()
                                      : e.quantity.toString(),
                                  fontBold,
                                  bodySize,
                                  align: pw.TextAlign.center),
                              _buildCell(moneyFmt.format(e.price.toDouble()),
                                  fontBold, bodySize,
                                  align: pw.TextAlign.right),
                              _buildCell(moneyFmt.format(e.total.toDouble()),
                                  fontBold, bodySize,
                                  align: pw.TextAlign.right),
                            ],
                          )),
                    ],
                  ),

                  pw.SizedBox(height: 2),
                  pw.Divider(thickness: 1, borderStyle: pw.BorderStyle.dashed),

                  // --- TOTALS ---
                  pw.Container(
                    width: double.infinity,
                    child: pw.Column(
                      children: [
                        if (totalReturns > 0) ...[
                          _buildTotalRow('รวมยอดซื้อ', moneyFmt.format(totalPurchases),
                              fontBold, bodySize),
                          _buildTotalRow(
                              'หักยอดคืน',
                              '-${moneyFmt.format(totalReturns)}',
                              fontBold,
                              bodySize),
                        ] else if (totalDiscount > 0) ...[
                          _buildTotalRow('รวมเป็นเงิน', moneyFmt.format(calculatedTotal),
                              fontBold, bodySize),
                        ],
                        if (totalDiscount > 0)
                          _buildTotalRow(
                              'ส่วนลด',
                              '-${moneyFmt.format(totalDiscount)}',
                              fontBold,
                              bodySize),
                        pw.SizedBox(height: 2),
                        _buildTotalRow(
                            grandTotal < 0 ? (isCreditReturn ? 'คืนสินค้าลดหนี้' : 'คืนเงินลูกค้า') : 'ยอดสุทธิ',
                            moneyFmt.format(grandTotal < 0 ? grandTotal.abs() : grandTotal),
                            fontBold, bodySize + 4),
                        pw.SizedBox(height: 2),
                      ],
                    ),
                  ),

                  pw.Divider(thickness: 1),

                  // --- PAYMENTS ---
                  // ✅ User Request: Show only Total Received, no breakdown
                  if (grandTotal < 0)
                    _buildTotalRow(isCreditReturn ? 'ลดหนี้' : 'จ่ายคืน',
                        moneyFmt.format(grandTotal.abs()), fontBold, bodySize)
                  else ...[
                    _buildTotalRow('รับเงิน', moneyFmt.format(received), fontBold, bodySize),
                    _buildTotalRow('เงินทอน', moneyFmt.format(change), fontBold, bodySize),
                  ],

                  // --- REMARK / หมายเหตุ (กรองแท็กระบบ [ESP32 Confirmed] ออกเสมอตามคำสั่งพี่ติ) ---
                  if (cleanPdfRemark != null && cleanPdfRemark.isNotEmpty) ...[
                    pw.SizedBox(height: 4),
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                      decoration: const pw.BoxDecoration(
                        color: PdfColors.grey100,
                      ),
                      child: pw.Text('หมายเหตุ: $cleanPdfRemark',
                          style: pw.TextStyle(
                              font: fontBold,
                              fontSize: bodySize,
                              color: PdfColors.black)),
                    ),
                  ],

                  // 8. ส่วนท้าย
                  if (footer.isNotEmpty) ...[
                    pw.SizedBox(height: 5),
                    pw.Text(footer,
                        style: pw.TextStyle(
                            font: font,
                            fontSize: bodySize,
                            color: PdfColors.grey700),
                        textAlign: pw.TextAlign.center),
                  ],

                  // --- LINE OA Membership Invitation ---
                  if (showLineOa &&
                      (lineOaQrBytes != null ||
                          (lineOaUrl != null && lineOaUrl.isNotEmpty))) ...[
                    pw.SizedBox(height: 6),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      decoration: pw.BoxDecoration(
                        border:
                            pw.Border.all(color: PdfColors.grey400, width: 0.5),
                        borderRadius:
                            const pw.BorderRadius.all(pw.Radius.circular(4)),
                      ),
                      child: pw.Column(
                        children: [
                          pw.Text(
                            "📲 สมัครสมาชิกกับเรา",
                            style: pw.TextStyle(
                                font: fontBold,
                                fontSize: bodySize,
                                color: PdfColors.black),
                          ),
                          pw.Text(
                            "รับแต้มสะสม & สิทธิพิเศษมากมาย",
                            style: pw.TextStyle(
                                font: font,
                                fontSize: bodySize - 1,
                                color: PdfColors.grey700),
                          ),
                          pw.SizedBox(height: 4),
                          if (lineOaQrBytes != null)
                            pw.Image(pw.MemoryImage(lineOaQrBytes),
                                width: 55, height: 55)
                          else if (lineOaUrl != null && lineOaUrl.isNotEmpty)
                            pw.BarcodeWidget(
                              barcode: pw.Barcode.qrCode(),
                              data: lineOaUrl,
                              width: 55,
                              height: 55,
                            ),
                          if (lineOaId != null && lineOaId.isNotEmpty) ...[
                            pw.SizedBox(height: 2),
                            pw.Text("LINE: $lineOaId",
                                style: pw.TextStyle(
                                    font: fontBold,
                                    fontSize: 7.5,
                                    color: PdfColors.grey800)),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // จบเอกสาร
                  pw.SizedBox(height: 8),
                  pw.Text("RD:${orderId.toString().padLeft(6, '0')}",
                      style: pw.TextStyle(
                          font: font, fontSize: 8, color: PdfColors.grey500)),

                  // --- SIGNATURE ---
                  if (!is80mm) ...[
                    pw.SizedBox(height: 40),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                      children: [
                        _buildSignatureBlock('ผู้รับเงิน', font, bodySize),
                        _buildSignatureBlock(
                            'ผู้ส่งของ/ลูกค้า', font, bodySize),
                      ],
                    ),
                  ],

                  pw.SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  // --- Helper Widgets ---

  static pw.Widget _buildCell(String text, pw.Font font, double size,
      {pw.TextAlign align = pw.TextAlign.left}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Text(text,
          style: pw.TextStyle(font: font, fontSize: size), textAlign: align),
    );
  }

  static pw.Widget _buildTotalRow(
      String label, String value, pw.Font font, double size) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: pw.TextStyle(font: font, fontSize: size)),
        pw.Text(value, style: pw.TextStyle(font: font, fontSize: size)),
      ],
    );
  }

  static pw.Widget _buildSignatureBlock(
      String label, pw.Font font, double size) {
    return pw.Column(
      children: [
        pw.Container(width: 120, height: 1, color: PdfColors.black),
        pw.SizedBox(height: 5),
        pw.Text(label, style: pw.TextStyle(font: font, fontSize: size)),
      ],
    );
  }

  static String _thaiMonth(String monthStr) {
    int month = int.tryParse(monthStr) ?? 1;
    const months = [
      'ม.ค.',
      'ก.พ.',
      'มี.ค.',
      'เม.ย.',
      'พ.ค.',
      'มิ.ย.',
      'ก.ค.',
      'ส.ค.',
      'ก.ย.',
      'ต.ค.',
      'พ.ย.',
      'ธ.ค.'
    ];
    if (month >= 1 && month <= 12) return months[month - 1];
    return monthStr;
  }
}
