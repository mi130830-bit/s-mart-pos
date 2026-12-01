import 'dart:typed_data';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

import '../../../models/order_item.dart';
import '../../../models/customer.dart';
import '../../../screens/pos/payment_modal/dialogs/customer_tax_info_dialog.dart';
import '../core/print_core_service.dart';
import '../utils/print_settings_helper.dart';
import '../utils/print_data_helper.dart';

import '../../order_signature_service.dart';
import '../../tax_invoice_service.dart';
import '../../pdf/tax_invoice_pdf.dart';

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
    DateTime? issuedAt,
    Uint8List? signatureBytes,
  }) async {
    final format = pageFormat ?? PdfPageFormat.a4;
    final cleanRemark = PrintDataHelper.sanitizeRemark(remark);
    final shopInfo = await PrintDataHelper.getShopInfo();
    final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
    final validCustomer =
        await PrintDataHelper.refreshCustomer(customer) ?? customer;
    final Uint8List? effectiveSignature = signatureBytes ??
        (orderId > 0
            ? await OrderSignatureService().getOrderSignature(orderId)
            : null);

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
      issuedAt: issuedAt,
      signatureBytes: effectiveSignature,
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
    DateTime? issuedAt,
    Uint8List? signatureBytes,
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
        issuedAt: issuedAt,
        signatureBytes: signatureBytes,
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

  /// Merges customer master fields with fields locked on an existing [TaxInvoiceRecord].
  static Customer mergeCustomerWithTaxInvoice(
    Customer base,
    TaxInvoiceRecord? taxInv,
  ) {
    if (taxInv == null) return base;
    return base.copyWith(
      firstName:
          taxInv.customerName.isNotEmpty ? taxInv.customerName : base.firstName,
      taxId: (base.taxId?.trim().isNotEmpty == true)
          ? base.taxId
          : taxInv.customerTaxId,
      address: (base.address?.trim().isNotEmpty == true)
          ? base.address
          : taxInv.customerAddress,
      branch: taxInv.customerBranch.isNotEmpty
          ? taxInv.customerBranch
          : base.branch,
      phone: (base.phone?.trim().isNotEmpty == true)
          ? base.phone
          : taxInv.customerPhone,
    );
  }

  /// Prompts whether to reprint an already-issued tax invoice as Copy or Original.
  static Future<String?> confirmCopyOrOriginal(
    BuildContext context,
    String? invoiceNum,
  ) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.print, color: Colors.indigo),
            SizedBox(width: 8),
            Text('เลือกรูปแบบใบกำกับภาษี'),
          ],
        ),
        content: Text(
          'บิลนี้ออกใบกำกับภาษีเลขที่ ${invoiceNum ?? "-"} ไปแล้ว\n'
          'คุณต้องการพิมพ์แบบใด?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'CANCEL'),
            child: const Text('ยกเลิก'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'COPY'),
            child: const Text('[ สำเนา / COPY ]'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
            onPressed: () => Navigator.pop(ctx, 'ORIGINAL'),
            child: const Text('[ ต้นฉบับ / ORIGINAL ]',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// Issues (if not yet recorded) or reprints a full tax invoice / delivery tax invoice
  /// for an existing order (e.g. from Debtor List or Order Detail after delivery signature arrives).
  static Future<void> issueOrPrintOrderTaxInvoice(
    BuildContext context, {
    required int orderId,
    required List<OrderItem> items,
    required Map<String, dynamic> orderData,
    required Customer customer,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    String? cashierName,
    bool forceCreditHeader = false,
  }) async {
    final taxSvc = TaxInvoiceService();
    TaxInvoiceRecord? taxInv = await taxSvc.getTaxInvoiceByOrderId(orderId);
    bool isCopy = false;

    if (taxInv != null && taxInv.status == 'PENDING') {
      if (!context.mounted) return;
      final approve = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('อนุมัติออกใบกำกับภาษี'),
          content: Text(
            'บิลนี้มีคำขอใบกำกับภาษีรออนุมัติอยู่\n'
            'ลูกค้า: ${taxInv!.customerName}\n'
            'ต้องการอนุมัติรันเลขและพิมพ์เลยหรือไม่?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo),
              child: const Text('อนุมัติ & สั่งพิมพ์',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (approve != true) return;
      taxInv = await taxSvc.approvePendingTaxInvoice(taxInv.id!);
      if (taxInv == null) return;
    } else if (taxInv != null && taxInv.status == 'COMPLETED') {
      if (!context.mounted) return;
      final choice = await confirmCopyOrOriginal(context, taxInv.invoiceNumber);
      if (choice == null || choice == 'CANCEL') return;
      isCopy = (choice == 'COPY');
    }

    Customer effectiveCustomer = mergeCustomerWithTaxInvoice(customer, taxInv);
    final double grandTotal =
        double.tryParse(orderData['grandTotal']?.toString() ?? '') ?? 0.0;
    final double discount =
        double.tryParse(orderData['discount']?.toString() ?? '') ?? 0.0;
    final double total =
        double.tryParse(orderData['total']?.toString() ?? '') ?? grandTotal;
    final String? remark =
        orderData['notes']?.toString() ?? orderData['note']?.toString();

    if (taxInv == null) {
      // Check customer tax info before issuing a new official tax invoice number
      final taxId =
          (effectiveCustomer.taxId ?? effectiveCustomer.nationalId ?? '').trim();
      final address = (effectiveCustomer.address ?? '').trim();
      if (taxId.length != 13 || address.isEmpty) {
        if (!context.mounted) return;
        final updated = await CustomerTaxInfoDialog.show(
          context,
          customer: effectiveCustomer,
        );
        if (updated == null) return;
        effectiveCustomer = updated;
      }

      // Guard against silently crossing VAT months when issuing later from Debtor screen
      final orderDate =
          DateTime.tryParse(orderData['createdAt']?.toString() ?? '');
      final now = DateTime.now();
      if (orderDate != null &&
          (orderDate.year != now.year || orderDate.month != now.month)) {
        if (!context.mounted) return;
        final confirmCrossMonth = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('⚠️ บิลนี้ส่งของเดือนก่อน'),
            content: Text(
              'บิล #$orderId เปิดขายเมื่อวันที่ ${DateFormat('dd/MM/yyyy').format(orderDate)}\n'
              'หากออกเลขใบกำกับภาษีวันนี้ (${DateFormat('dd/MM/yyyy').format(now)}) '
              'ยอด VAT ขายจะเข้างวดเดือนปัจจุบัน\nต้องการออกใบกำกับภาษีต่อหรือไม่?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
                child: const Text('ยืนยันออกใบกำกับภาษี',
                    style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
        if (confirmCrossMonth != true) return;
      }

      final nextSeq = await taxSvc.getNextInvoiceNumberAndIncrement();
      final String officialNum = nextSeq['invoiceNumber'] as String;
      final int bookNum = nextSeq['bookNumber'] as int;
      final int seqNum = nextSeq['seqNumber'] as int;
      final double netBeforeVat =
          ((grandTotal * 100 / 107.0) * 100).round() / 100;
      final double vatAmount = ((grandTotal - netBeforeVat) * 100).round() / 100;

      taxInv = await taxSvc.recordTaxInvoice(
        invoiceNumber: officialNum,
        bookNumber: bookNum,
        seqNumber: seqNum,
        orderId: orderId,
        customerId: effectiveCustomer.id > 0 ? effectiveCustomer.id : null,
        customerName: effectiveCustomer.name.isNotEmpty
            ? effectiveCustomer.name
            : effectiveCustomer.firstName,
        customerTaxId: effectiveCustomer.taxId ?? effectiveCustomer.nationalId,
        customerBranch: effectiveCustomer.branch ?? 'สำนักงานใหญ่',
        customerAddress: effectiveCustomer.address,
        customerPhone: effectiveCustomer.phone,
        totalBeforeVat: netBeforeVat,
        vatAmount: vatAmount,
        grandTotal: grandTotal,
        vatRate: 7.0,
        paperFormat: pageFormat.height < 650 ? 'a5' : 'a4',
        cashierName: cashierName ?? 'Admin',
        remark: remark,
        status: 'COMPLETED',
      );
    }

    final bool isCredit = forceCreditHeader ||
        await OrderSignatureService().isOrderCreditSale(
          orderId,
          orderRow: orderData,
        );
    final DateTime? issuedAt =
        taxInv.createdAt ?? DateTime.tryParse(orderData['createdAt']?.toString() ?? '');

    await printTaxInvoice(
      orderId: orderId,
      items: items,
      total: total,
      discount: discount,
      grandTotal: grandTotal,
      vatRate: taxInv.vatRate,
      customer: effectiveCustomer,
      pageFormat: pageFormat,
      cashierName: cashierName ?? taxInv.cashierName,
      remark: remark,
      isCopy: isCopy,
      isCreditSale: isCredit,
      invoiceNumberOverride: taxInv.invoiceNumber,
      issuedAt: issuedAt ?? DateTime.now(),
    );
  }
}
