import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:decimal/decimal.dart';

import '../../../models/order_item.dart';
import '../../../models/customer.dart';
import '../core/print_core_service.dart';
import '../utils/print_settings_helper.dart';
import '../utils/print_data_helper.dart';

import '../../pdf/tax_invoice_pdf.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

class TaxInvoiceHandler {
  /// สร้างข้อมูลไบต์ PDF ของใบกำกับภาษีเต็มรูป (รองรับทั้ง A4 และ A5)
  static Future<Uint8List> generateTaxInvoiceBytes({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    double discount = 0.0,
    required double grandTotal,
    double vatRate = 7.0,
    required Customer customer,
    PdfPageFormat? pageFormat,
    String? cashierName,
    String? remark,
    bool isCopy = false,
    bool isCreditSale = false,
    String? invoiceNumberOverride,
  }) async {
    final format = pageFormat ?? PdfPageFormat.a4;
    final cleanRemark = PrintDataHelper.sanitizeRemark(remark);
    final shopInfo = await PrintDataHelper.getShopInfo();
    final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
    final validCustomer =
        await PrintDataHelper.refreshCustomer(customer) ?? customer;

    return TaxInvoicePdf.generate(
      orderId: orderId,
      items: items,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      vatRate: vatRate,
      customer: validCustomer,
      shopInfo: shopInfo,
      shopLogoBytes: shopLogoBytes,
      pageFormat: format,
      cashierName: cashierName,
      remark: cleanRemark,
      isCopy: isCopy,
      isCreditSale: isCreditSale,
      invoiceNumberOverride: invoiceNumberOverride,
    );
  }

  /// สั่งพิมพ์ หรือเปิดหน้า Preview ใบกำกับภาษีเต็มรูป
  static Future<void> printTaxInvoice({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    double discount = 0.0,
    required double grandTotal,
    double vatRate = 7.0,
    required Customer customer,
    PdfPageFormat? pageFormat,
    Printer? printerOverride,
    bool isPreview = false,
    String? cashierName,
    String? remark,
    bool isCopy = false,
    bool isCreditSale = false,
    String? invoiceNumberOverride,
  }) async {
    try {
      final format = pageFormat ?? PdfPageFormat.a4;
      final bytes = await generateTaxInvoiceBytes(
        orderId: orderId,
        items: items,
        total: total,
        discount: discount,
        grandTotal: grandTotal,
        vatRate: vatRate,
        customer: customer,
        pageFormat: format,
        cashierName: cashierName,
        remark: remark,
        isCopy: isCopy,
        isCreditSale: isCreditSale,
        invoiceNumberOverride: invoiceNumberOverride,
      );

      final printer = printerOverride ??
          await PrintSettingsHelper.getPrinterBySettingKey(
              PrintSettingsHelper.keyTaxPrinter);

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: 'TaxInvoice_$orderId',
        format: format,
        printer: printer,
        isPreview: isPreview,
      );
    } catch (e) {
      debugPrint('❌ printTaxInvoice Error: $e');
    }
  }

  static Future<void> testA5Document(Printer? printer) async {
    try {
      final pdf = pw.Document();
      final fontData = await rootBundle.load('assets/fonts/sarabun/Sarabun-Regular.ttf');
      final ttf = pw.Font.ttf(fontData);
      final style = pw.TextStyle(font: ttf, fontSize: 14);
      final headerStyle = pw.TextStyle(font: ttf, fontSize: 18, fontWeight: pw.FontWeight.bold);

      pdf.addPage(
        pw.Page(
          pageFormat: PrintSettingsHelper.formatA5,
          build: (pw.Context context) {
            return pw.Padding(
              padding: const pw.EdgeInsets.all(20),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Center(
                    child: pw.Text('ทดสอบ A5 สำหรับ Epson LQ-310', style: headerStyle),
                  ),
                  pw.SizedBox(height: 20),
                  pw.Text('วันที่พิมพ์: ${DateTime.now().toString()}', style: style),
                  pw.Divider(),
                  pw.SizedBox(height: 10),
                  pw.Text('รายการสินค้าทดสอบ (Test Items):', style: style),
                  pw.SizedBox(height: 5),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('1. สินค้าตัวอย่าง A', style: style),
                      pw.Text('100.00', style: style),
                    ],
                  ),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('2. สินค้าตัวอย่าง B', style: style),
                      pw.Text('250.00', style: style),
                    ],
                  ),
                  pw.Divider(),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.end,
                    children: [
                      pw.Text('รวมทั้งสิ้น: 350.00 บาท', style: headerStyle),
                    ],
                  ),
                  pw.Spacer(),
                  pw.Center(
                      child: pw.Text('... End of Test ...',
                          style: style.copyWith(fontSize: 10))),
                ],
              ),
            );
          },
        ),
      );

      final bytes = await pdf.save();

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: 'Test_A5_LQ310',
        format: PrintSettingsHelper.formatA5,
        printer: printer,
        isPreview: false,
      );
    } catch (e) {
      debugPrint('Error testing A5 document: $e');
    }
  }

  static Future<Uint8List> testTaxInvoicePreview({PdfPageFormat? pageFormat}) async {
    final format = pageFormat ?? PdfPageFormat.a4;
    final shopInfo = await PrintDataHelper.getShopInfo();
    final dummyItems = List.generate(
      3,
      (index) => OrderItem(
        productId: index + 1,
        productName: 'ปูนซีเมนต์ปอร์ตแลนด์ ชนิด 1 ตัวอย่าง ${index + 1}',
        price: Decimal.fromInt(160),
        quantity: Decimal.fromInt(10),
        total: Decimal.fromInt(1600),
      ),
    );

    final customer = Customer(
      id: 1,
      firstName: 'บริษัท ส.บริการ รับเหมาก่อสร้าง',
      lastName: 'จำกัด',
      address: '923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150',
      phone: '056-123456',
      taxId: '0675558001234',
      memberCode: 'MEM-001',
      currentPoints: 120,
    );

    final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
    return TaxInvoicePdf.generate(
      orderId: 1001,
      items: dummyItems,
      total: 4800.0,
      grandTotal: 4800.0,
      vatRate: 7.0,
      customer: customer,
      shopInfo: shopInfo,
      shopLogoBytes: shopLogoBytes,
      pageFormat: format,
      cashierName: 'แอดมิน',
      isCopy: false,
    );
  }

  static Future<void> testTaxInvoice(Printer? printer, bool isPreview, {PdfPageFormat? pageFormat}) async {
    final format = pageFormat ?? PdfPageFormat.a4;
    final bytes = await testTaxInvoicePreview(pageFormat: format);
    await PrintCoreService.printDocument(
      bytes: bytes,
      printer: printer,
      docName: 'Test_Tax_Invoice',
      format: format,
      isPreview: isPreview,
    );
  }
}
