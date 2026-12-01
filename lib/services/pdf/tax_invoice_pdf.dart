import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../models/order_item.dart';
import '../../models/customer.dart';
import '../../models/shop_info.dart';
import '../utils/thai_baht_text.dart';
import 'pdf_helper.dart';

/// ตัวสร้างไฟล์ PDF ใบกำกับภาษี / ใบเสร็จรับเงินเต็มรูป (Tax Invoice / Receipt)
/// ถูกต้องตามมาตรา 86/4 แห่งประมวลรัษฎากร (กรมสรรพากร)
/// รองรับทั้งขนาด A4 (เต็มแผ่น) และ A5 (ครึ่งแผ่น)
class TaxInvoicePdf {
  static Future<Uint8List> generate({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    double discount = 0.0,
    required double grandTotal,
    double vatRate = 7.0,
    required Customer customer,
    required PdfPageFormat pageFormat,
    required ShopInfo shopInfo,
    String? cashierName,
    String? remark,
    Uint8List? shopLogoBytes,
    bool isCopy = false,
    bool isCreditSale = false,
    String? invoiceNumberOverride,
    DateTime? issuedAt,
    Uint8List? signatureBytes,
  }) async {
    final font = await PdfHelper.getFontRegular();
    final fontBold = await PdfHelper.getFontBold();
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: font,
        bold: fontBold,
      ),
    );
    final logo = shopLogoBytes != null ? pw.MemoryImage(shopLogoBytes) : null;
    final moneyFmt = NumberFormat('#,##0.00');

    // 1. คำนวณตัวเลขและภาษีมูลค่าเพิ่ม (ถอดใน VAT Inclusive) ทศนิยม 2 ตำแหน่งเป๊ะ
    final double finalGrandTotal =
        grandTotal > 0 ? grandTotal : (total - discount);
    final double netBeforeVat =
        ((finalGrandTotal * 100 / (100 + vatRate)) * 100).round() / 100;
    final double vatAmount =
        ((finalGrandTotal - netBeforeVat) * 100).round() / 100;

    // ตัวหนังสือภาษาไทยกำกับยอดสุทธิ
    final String bahtText = ThaiBahtText.format(finalGrandTotal);

    // 2. ปรับ Layout ตามขนาดกระดาษ (A4 vs A5)
    final bool isA4 = pageFormat.height > 700;
    final int itemsPerPage = isA4 ? 18 : 8;

    final double globalFontSize = isA4 ? 9.5 : 8.0;
    final double headerFontSize = isA4 ? 10.0 : 8.0;
    final double titleFontSize = isA4 ? 15.0 : 12.0;
    final double shopNameFontSize = isA4 ? 15.0 : 12.5;
    final double cellPaddingVertical = isA4 ? 3.0 : 1.5;

    final int totalPages =
        items.isEmpty ? 1 : (items.length / itemsPerPage).ceil();

    final effectiveDate = issuedAt ?? DateTime.now();
    final dateStr = DateFormat('dd/MM/yyyy').format(effectiveDate);
    final timeStr = DateFormat('HH:mm').format(effectiveDate);
    final invoiceNumber = invoiceNumberOverride ?? 'INV-${orderId.toString().padLeft(6, '0')}';

    for (int i = 0; i < totalPages; i++) {
      final int start = i * itemsPerPage;
      final int end = (start + itemsPerPage < items.length)
          ? start + itemsPerPage
          : items.length;
      final List<OrderItem> chunkItems =
          items.isNotEmpty ? items.sublist(start, end) : <OrderItem>[];
      final bool isLastPage = (i == totalPages - 1);

      pdf.addPage(
        pw.Page(
          pageTheme: pw.PageTheme(
            pageFormat: pageFormat,
            margin: pw.EdgeInsets.all(
              isA4 ? 1.0 * PdfPageFormat.cm : 0.6 * PdfPageFormat.cm,
            ),
            theme: pw.ThemeData.withFont(base: font, bold: fontBold),
          ),
          build: (pw.Context context) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // 1. หัวเอกสาร: ข้อมูลผู้ขาย & ข้อมูลใบกำกับภาษี
                _buildHeader(
                  shopInfo: shopInfo,
                  logo: logo,
                  invoiceNumber: invoiceNumber,
                  dateStr: dateStr,
                  timeStr: timeStr,
                  cashierName: cashierName,
                  isCopy: isCopy,
                  isCreditSale: isCreditSale,
                  pageNumber: i + 1,
                  totalPages: totalPages,
                  font: font,
                  fontBold: fontBold,
                  shopNameFontSize: shopNameFontSize,
                  headerFontSize: headerFontSize,
                  titleFontSize: titleFontSize,
                ),

                pw.SizedBox(height: isA4 ? 6 : 3),
                pw.Divider(thickness: 0.5, color: PdfColors.grey500),
                pw.SizedBox(height: isA4 ? 6 : 3),

                // 2. ข้อมูลผู้ซื้อ (ลูกค้า)
                _buildCustomerSection(
                  customer: customer,
                  font: font,
                  fontBold: fontBold,
                  fontSize: globalFontSize,
                  isA4: isA4,
                ),

                pw.SizedBox(height: isA4 ? 8 : 4),

                // 3. ตารางรายการสินค้า — ใช้ LayoutBuilder วัดความสูงจริงที่เหลือ
                // แล้วหารด้วย itemsPerPage เพื่อให้แถวพอดีหน้ากระดาษ A4/A5 ทุกกรณี
                pw.Expanded(
                  child: pw.LayoutBuilder(
                    builder: (pw.Context ctx, pw.BoxConstraints? cst) {
                      // ความสูงของ Header row ≈ fontSize * 1.5 + (paddingVertical+1)*2
                      final double headerRowH =
                          globalFontSize * 1.5 + (cellPaddingVertical + 1) * 2;
                      // ความสูงที่เหลือให้แถวข้อมูล (ต้องมีขั้นต่ำ fontSize + 4 pt)
                      final double available = cst?.maxHeight ?? 400;
                      final double dataRowH =
                          ((available - headerRowH) / itemsPerPage)
                              .clamp(globalFontSize + 4.0, 48.0);
                      return _buildTable(
                        items: chunkItems,
                        startIndex: start + 1,
                        itemsPerPage: itemsPerPage,
                        moneyFmt: moneyFmt,
                        font: font,
                        fontBold: fontBold,
                        fontSize: globalFontSize,
                        paddingVertical: cellPaddingVertical,
                        fixedRowHeight: dataRowH,
                      );
                    },
                  ),
                ),

                pw.SizedBox(height: isA4 ? 4 : 2),

                // 4. ส่วนสรุปยอดเงิน ภาษี ตัวหนังสือ และช่องลงนาม (แสดงทุกหน้าแต่ยอดเงินเต็มหน้าสุดท้าย)
                _buildFooter(
                  netBeforeVat: netBeforeVat,
                  vatAmount: vatAmount,
                  grandTotal: finalGrandTotal,
                  bahtText: bahtText,
                  moneyFmt: moneyFmt,
                  font: font,
                  fontBold: fontBold,
                  fontSize: globalFontSize,
                  remark: remark,
                  isA4: isA4,
                  isLastPage: isLastPage,
                  isCreditSale: isCreditSale,
                  signatureBytes: signatureBytes,
                ),
              ],
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  // ── Header ──────────────────────────────────────────────────────────────────
  static pw.Widget _buildHeader({
    required ShopInfo shopInfo,
    required pw.ImageProvider? logo,
    required String invoiceNumber,
    required String dateStr,
    required String timeStr,
    required String? cashierName,
    required bool isCopy,
    bool isCreditSale = false,
    required int pageNumber,
    required int totalPages,
    required pw.Font font,
    required pw.Font fontBold,
    required double shopNameFontSize,
    required double headerFontSize,
    required double titleFontSize,
  }) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // ฝั่งซ้าย: โลโก้ & ข้อมูลร้านผู้ขาย (สำนักงานใหญ่)
        if (logo != null)
          pw.Container(
            width: 48,
            height: 48,
            margin: const pw.EdgeInsets.only(right: 10),
            child: pw.Image(logo),
          ),
        pw.Expanded(
          flex: 6,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                shopInfo.name.isNotEmpty ? shopInfo.name : 'ร้าน ส.บริการ ท่าข้าม',
                style: pw.TextStyle(font: fontBold, fontSize: shopNameFontSize),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                shopInfo.address.isNotEmpty
                    ? shopInfo.address
                    : '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150',
                style: pw.TextStyle(font: font, fontSize: headerFontSize),
                maxLines: 2,
              ),
              pw.SizedBox(height: 1),
              pw.Row(children: [
                pw.Text(
                  'เลขประจำตัวผู้เสียภาษี: ${shopInfo.taxId.isNotEmpty ? shopInfo.taxId : "-"}',
                  style: pw.TextStyle(font: fontBold, fontSize: headerFontSize),
                ),
                pw.SizedBox(width: 8),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: pw.BoxDecoration(
                    border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey700),
                    borderRadius: pw.BorderRadius.circular(2),
                  ),
                  child: pw.Text(
                    'สำนักงานใหญ่',
                    style: pw.TextStyle(font: font, fontSize: headerFontSize - 1),
                  ),
                ),
              ]),
              if (shopInfo.phone.isNotEmpty)
                pw.Text(
                  'โทร: ${shopInfo.phone}',
                  style: pw.TextStyle(font: font, fontSize: headerFontSize),
                ),
            ],
          ),
        ),

        pw.SizedBox(width: 10),

        // ฝั่งขวา: ชื่อเอกสาร & ข้อมูลบิล
        pw.Expanded(
          flex: 4,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                isCreditSale
                    ? 'ใบส่งของ / ใบกำกับภาษี'
                    : 'ใบกำกับภาษี / ใบเสร็จรับเงิน',
                style: pw.TextStyle(font: fontBold, fontSize: titleFontSize),
              ),
              pw.Text(
                isCreditSale
                    ? 'DELIVERY ORDER / TAX INVOICE'
                    : 'TAX INVOICE / RECEIPT',
                style: pw.TextStyle(font: font, fontSize: headerFontSize - 1),
              ),
              pw.SizedBox(height: 3),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: pw.BoxDecoration(
                  color: isCopy ? PdfColors.grey200 : PdfColors.grey100,
                  border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey700),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Text(
                  isCopy ? '[ สำเนา / COPY ]' : '[ ต้นฉบับ / ORIGINAL ]',
                  style: pw.TextStyle(
                    font: fontBold,
                    fontSize: headerFontSize,
                    color: PdfColors.black,
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text('เลขที่ (No.): $invoiceNumber',
                  style: pw.TextStyle(font: fontBold, fontSize: headerFontSize)),
              pw.Text('วันที่ (Date): $dateStr $timeStr',
                  style: pw.TextStyle(font: font, fontSize: headerFontSize)),
              pw.Text('หน้า (Page): $pageNumber / $totalPages',
                  style: pw.TextStyle(font: font, fontSize: headerFontSize - 1)),
            ],
          ),
        ),
      ],
    );
  }

  // ── Customer Info ───────────────────────────────────────────────────────────
  static pw.Widget _buildCustomerSection({
    required Customer customer,
    required pw.Font font,
    required pw.Font fontBold,
    required double fontSize,
    required bool isA4,
  }) {
    final fullName = customer.name.isNotEmpty
        ? customer.name
        : '${customer.firstName} ${customer.lastName ?? ""}'.trim();
    final displayName = fullName.isNotEmpty ? fullName : 'ลูกค้าทั่วไป (สด)';

    final rawTaxId = (customer.taxId != null && customer.taxId!.trim().isNotEmpty)
        ? customer.taxId!.trim()
        : (customer.nationalId != null && customer.nationalId!.trim().isNotEmpty)
            ? customer.nationalId!.trim()
            : '-';

    final address = customer.address?.trim().isNotEmpty == true
        ? customer.address!.trim()
        : '-';

    return pw.Container(
      padding: pw.EdgeInsets.all(isA4 ? 6 : 4),
      decoration: pw.BoxDecoration(
        border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey400),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // ฝั่งซ้าย: ชื่อและที่อยู่ผู้ซื้อ
          pw.Expanded(
            flex: 6,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(children: [
                  pw.Text('ชื่อผู้ซื้อ: ',
                      style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                  pw.Expanded(
                    child: pw.Text(displayName,
                        style: pw.TextStyle(font: fontBold, fontSize: fontSize),
                        overflow: pw.TextOverflow.clip),
                  ),
                ]),
                pw.SizedBox(height: 2),
                pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text('ที่อยู่: ',
                      style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                  pw.Expanded(
                    child: pw.Text(address,
                        style: pw.TextStyle(font: font, fontSize: fontSize),
                        maxLines: 2),
                  ),
                ]),
              ],
            ),
          ),
          pw.SizedBox(width: 10),
          // ฝั่งขวา: เลขผู้เสียภาษีและสาขา
          pw.Expanded(
            flex: 4,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(children: [
                  pw.Text('เลขผู้เสียภาษี: ',
                      style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                  pw.Text(rawTaxId,
                      style: pw.TextStyle(font: font, fontSize: fontSize)),
                ]),
                pw.SizedBox(height: 2),
                pw.Row(children: [
                  pw.Text('สาขา: ',
                      style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                  pw.Text(
                      (displayName.contains('บริษัท') ||
                              displayName.contains('ห้างหุ้นส่วน') ||
                              displayName.contains('หจก') ||
                              displayName.contains('บจก'))
                          ? ((customer.branch?.trim().isNotEmpty == true)
                              ? customer.branch!.trim()
                              : 'สำนักงานใหญ่')
                          : '-',
                      style: pw.TextStyle(font: font, fontSize: fontSize)),
                ]),
                if ((customer.phone ?? '').isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Row(children: [
                    pw.Text('โทร: ',
                        style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                    pw.Text(customer.phone!,
                        style: pw.TextStyle(font: font, fontSize: fontSize)),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Table ───────────────────────────────────────────────────────────────────
  static pw.Widget _buildTable({
    required List<OrderItem> items,
    required int startIndex,
    required int itemsPerPage,
    required NumberFormat moneyFmt,
    required pw.Font font,
    required pw.Font fontBold,
    required double fontSize,
    required double paddingVertical,
    required double fixedRowHeight, // ความสูงต่อแถวที่คำนวณจาก LayoutBuilder
  }) {
    return pw.Table(
      border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey500),
      columnWidths: {
        0: pw.FixedColumnWidth(fontSize * 3.8), // ลำดับ
        1: const pw.FlexColumnWidth(5.0),       // รายการ
        2: pw.FixedColumnWidth(fontSize * 4.0), // จำนวน
        3: pw.FixedColumnWidth(fontSize * 6.5), // ราคา/หน่วย
        4: pw.FixedColumnWidth(fontSize * 7.0), // จำนวนเงิน
      },
      children: [
        // Header row — ความสูงตามธรรมชาติ (ไม่บังคับ fixedRowHeight)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            _cell('ลำดับ', fontBold, fontSize,
                align: pw.TextAlign.center, paddingVertical: paddingVertical + 1),
            _cell('รายการสินค้า / บริการ (Description)', fontBold, fontSize,
                align: pw.TextAlign.left, paddingVertical: paddingVertical + 1),
            _cell('จำนวน', fontBold, fontSize,
                align: pw.TextAlign.center, paddingVertical: paddingVertical + 1),
            _cell('ราคา/หน่วย', fontBold, fontSize,
                align: pw.TextAlign.right, paddingVertical: paddingVertical + 1),
            _cell('จำนวนเงิน (บาท)', fontBold, fontSize,
                align: pw.TextAlign.right, paddingVertical: paddingVertical + 1),
          ],
        ),

        // แถวข้อมูลสินค้า — บังคับความสูงด้วย fixedRowHeight
        ...items.asMap().entries.map((entry) {
          final item = entry.value;
          final double priceVal = item.price.toDouble();
          final double rowTotalVal = (item.price * item.quantity).toDouble();

          return pw.TableRow(
            children: [
              _cellFixed('${startIndex + entry.key}', font, fontSize, fixedRowHeight,
                  align: pw.TextAlign.center),
              _cellFixed(item.productName, font, fontSize, fixedRowHeight,
                  align: pw.TextAlign.left),
              _cellFixed('${item.quantity}', font, fontSize, fixedRowHeight,
                  align: pw.TextAlign.center),
              _cellFixed(moneyFmt.format(priceVal), font, fontSize, fixedRowHeight,
                  align: pw.TextAlign.right),
              _cellFixed(moneyFmt.format(rowTotalVal), font, fontSize, fixedRowHeight,
                  align: pw.TextAlign.right),
            ],
          );
        }),

        // แถวว่าง — ความสูงเท่ากับ fixedRowHeight เพื่อให้ตารางชิดเต็มหน้ากระดาษ
        ...List.generate(
          (itemsPerPage - items.length).clamp(0, itemsPerPage),
          (_) => pw.TableRow(
            children: List.generate(5, (_) => pw.SizedBox(height: fixedRowHeight)),
          ),
        ),
      ],
    );
  }

  /// Cell สำหรับแถวข้อมูล: บังคับ height ด้วย Container เพื่อให้แถวพอดีหน้ากระดาษ
  static pw.Widget _cellFixed(
    String text,
    pw.Font font,
    double fontSize,
    double rowHeight, {
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    pw.Alignment alignment;
    switch (align) {
      case pw.TextAlign.center:
        alignment = pw.Alignment.center;
        break;
      case pw.TextAlign.right:
        alignment = pw.Alignment.centerRight;
        break;
      default:
        alignment = pw.Alignment.centerLeft;
    }
    return pw.Container(
      height: rowHeight,
      alignment: alignment,
      padding: const pw.EdgeInsets.symmetric(horizontal: 4.0),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(font: font, fontSize: fontSize),
        maxLines: 2,
      ),
    );
  }


  // ── Footer ──────────────────────────────────────────────────────────────────
  static pw.Widget _buildFooter({
    required double netBeforeVat,
    required double vatAmount,
    required double grandTotal,
    required String bahtText,
    required NumberFormat moneyFmt,
    required pw.Font font,
    required pw.Font fontBold,
    required double fontSize,
    required String? remark,
    required bool isA4,
    required bool isLastPage,
    bool isCreditSale = false,
    Uint8List? signatureBytes,
  }) {
    return pw.Column(
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // ฝั่งซ้าย: หมายเหตุ & ตัวหนังสือภาษาไทย
            pw.Expanded(
              flex: 6,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: double.infinity,
                    padding: pw.EdgeInsets.all(isA4 ? 6 : 4),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.grey100,
                      border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey400),
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('ตัวอักษร: ',
                            style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
                        pw.Expanded(
                          child: pw.Text(
                            isLastPage ? bahtText : '(ต่อหน้าถัดไป...)',
                            style: pw.TextStyle(font: fontBold, fontSize: fontSize),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (remark != null && remark.trim().isNotEmpty) ...[
                    pw.SizedBox(height: 3),
                    pw.Text('หมายเหตุ: ${remark.trim()}',
                        style: pw.TextStyle(font: font, fontSize: fontSize - 0.5)),
                  ],
                ],
              ),
            ),

            pw.SizedBox(width: 8),

            // ฝั่งขวา: ตารางยอดเงินและภาษี (จุดทศนิยม 2 ตำแหน่งเป๊ะ)
            pw.Expanded(
              flex: 4,
              child: pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey500),
                ),
                child: pw.Column(
                  children: [
                    _buildSummaryRow(
                      'รวมมูลค่าสินค้าก่อนภาษี:',
                      isLastPage ? moneyFmt.format(netBeforeVat) : '-',
                      font,
                      fontBold,
                      fontSize,
                    ),
                    pw.Divider(height: 1, thickness: 0.5, color: PdfColors.grey400),
                    _buildSummaryRow(
                      'ภาษีมูลค่าเพิ่ม (VAT 7%):',
                      isLastPage ? moneyFmt.format(vatAmount) : '-',
                      font,
                      fontBold,
                      fontSize,
                    ),
                    pw.Divider(height: 1, thickness: 0.5, color: PdfColors.grey400),
                    _buildSummaryRow(
                      'จำนวนเงินรวมทั้งสิ้น:',
                      isLastPage ? moneyFmt.format(grandTotal) : '-',
                      font,
                      fontBold,
                      fontSize + 1,
                      isBold: true,
                      bgColor: PdfColors.grey200,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        pw.SizedBox(height: isA4 ? 26 : 14),

        // ช่องลายมือชื่อ
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          children: [
            _buildSignatureBox(
              'ผู้รับสินค้า / บริการ',
              '(..................................................)',
              font,
              fontBold,
              fontSize,
              signatureBytes: signatureBytes,
              isA4: isA4,
            ),
            _buildSignatureBox(
              isCreditSale
                  ? 'ผู้ส่งสินค้า / ผู้มีอำนาจลงนาม'
                  : 'ผู้รับเงิน / ผู้มีอำนาจลงนาม',
              '(..................................................)',
              font,
              fontBold,
              fontSize,
              isA4: isA4,
            ),
          ],
        ),
      ],
    );
  }

  static pw.Widget _buildSummaryRow(
    String label,
    String value,
    pw.Font font,
    pw.Font fontBold,
    double fontSize, {
    bool isBold = false,
    PdfColor? bgColor,
  }) {
    return pw.Container(
      color: bgColor,
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label,
              style: pw.TextStyle(
                  font: isBold ? fontBold : font, fontSize: fontSize)),
          pw.Text(value,
              style: pw.TextStyle(
                  font: isBold ? fontBold : font, fontSize: fontSize)),
        ],
      ),
    );
  }

  static pw.Widget _buildSignatureBox(
    String role,
    String underline,
    pw.Font font,
    pw.Font fontBold,
    double fontSize, {
    Uint8List? signatureBytes,
    bool isA4 = true,
  }) {
    final double sigHeight = isA4 ? 32.0 : 24.0;
    return pw.Column(
      children: [
        pw.Stack(
          alignment: pw.Alignment.bottomCenter,
          children: [
            pw.SizedBox(height: sigHeight + 6),
            pw.Text(underline,
                style: pw.TextStyle(font: font, fontSize: fontSize - 1)),
            if (signatureBytes != null && signatureBytes.isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Container(
                  height: sigHeight,
                  width: fontSize * 12.0,
                  alignment: pw.Alignment.bottomCenter,
                  child: pw.Image(
                    pw.MemoryImage(
                        PdfHelper.alignSignatureToBottom(signatureBytes)),
                    fit: pw.BoxFit.contain,
                  ),
                ),
              ),
          ],
        ),
        pw.SizedBox(height: 3),
        pw.Text(role,
            style: pw.TextStyle(font: fontBold, fontSize: fontSize)),
        pw.SizedBox(height: 2),
        pw.Text('วันที่ ......./......./............',
            style: pw.TextStyle(font: font, fontSize: fontSize - 1.5)),
      ],
    );
  }

  static pw.Widget _cell(
    String text,
    pw.Font font,
    double fontSize, {
    pw.TextAlign align = pw.TextAlign.left,
    double paddingVertical = 2.0,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: 4.0, vertical: paddingVertical),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(font: font, fontSize: fontSize),
        maxLines: 2,
      ),
    );
  }
}
