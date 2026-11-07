import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:decimal/decimal.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../models/order_item.dart';
import '../../../models/customer.dart';
import '../../../models/payment_record.dart';
import '../../alert_service.dart';

import '../core/print_core_service.dart';
import '../utils/print_settings_helper.dart';
import '../utils/print_data_helper.dart';
import '../../pdf/thermal_receipt_pdf.dart';
import '../../pdf/delivery_note_pdf.dart';
import '../../settings_service.dart';

class CashReceiptHandler {
  static bool _safeBool(dynamic val, {bool defaultValue = true}) {
    if (val == null) return defaultValue;
    if (val is bool) return val;
    if (val is num) return val != 0;
    final s = val.toString().trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
    return defaultValue;
  }

  static Future<({bool showLineOa, String? lineOaUrl, String? lineOaId, Uint8List? lineOaQrBytes})> _getLineOaParams() async {
    final settings = SettingsService();
    final prefs = await SharedPreferences.getInstance();

    final showLineOa = settings.getString('show_line_oa_on_receipt') != null
        ? settings.getBool('show_line_oa_on_receipt', defaultValue: true)
        : _safeBool(prefs.get('show_line_oa_on_receipt'), defaultValue: true);
    final lineOaUrl = (settings.getString('line_oa_url')?.isNotEmpty ?? false)
        ? settings.getString('line_oa_url')
        : prefs.getString('line_oa_url');
    final lineOaId = (settings.getString('line_oa_id')?.isNotEmpty ?? false)
        ? settings.getString('line_oa_id')
        : prefs.getString('line_oa_id');
    final lineOaQrBase64 = (settings.getString('line_oa_qr_image_base64')?.isNotEmpty ?? false)
        ? settings.getString('line_oa_qr_image_base64')
        : prefs.getString('line_oa_qr_image_base64');

    Uint8List? lineOaQrBytes;
    if (lineOaQrBase64 != null && lineOaQrBase64.isNotEmpty) {
      try {
        lineOaQrBytes = base64Decode(lineOaQrBase64);
      } catch (_) {}
    }

    return (
      showLineOa: showLineOa,
      lineOaUrl: lineOaUrl,
      lineOaId: lineOaId,
      lineOaQrBytes: lineOaQrBytes,
    );
  }

  static Future<void> printReceipt({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    double discount = 0.0,
    required double grandTotal,
    required double received,
    required double change,
    List<PaymentRecord>? payments,
    Customer? customer,
    Printer? printerOverride,
    PdfPageFormat? pageFormatOverride,
    bool isPreview = false,
    bool useCashBillSettings = false,
    String? cashierName,
    String? remark,
    String billEntity = 'COMPANY',
    String? customBillNo,
  }) async {
    try {
      final cleanRemark = PrintDataHelper.sanitizeRemark(remark);
      final validCustomer = await PrintDataHelper.refreshCustomer(customer);
      final pageFormat = pageFormatOverride ??
          (useCashBillSettings
              ? await PrintSettingsHelper.getCashBillPageFormat()
              : await PrintSettingsHelper.getCashPageFormat());

      final shopInfo = await PrintDataHelper.getShopInfo();
      final effectiveShopInfo = billEntity == 'PERSONAL_OLD'
          ? shopInfo.copyWith(name: '', shortName: '', address: '', shortAddress: '', phone: '', taxId: '')
          : shopInfo;
      final shopLogoBytes = billEntity == 'PERSONAL_OLD' ? null : await PrintDataHelper.getShopLogoBytes();
      final printer = printerOverride ??
          await PrintSettingsHelper.getPrinterBySettingKey(
              useCashBillSettings ? PrintSettingsHelper.keyCashBillPrinter : PrintSettingsHelper.keyCashPrinter);
      final isThermal = pageFormat.width < 270;
      Uint8List bytes;

      if (isThermal) {
        final lineOa = await _getLineOaParams();

        bytes = await ThermalReceiptPdf.generate(
          orderId: orderId,
          items: items,
          total: total,
          discount: discount,
          grandTotal: grandTotal,
          received: received,
          change: change,
          payments: payments,
          customer: validCustomer,
          pageFormat: pageFormat,
          shopInfo: effectiveShopInfo,
          cashierName: cashierName,
          remark: cleanRemark,
          shopLogoBytes: shopLogoBytes,
          showLineOa: billEntity == 'PERSONAL_OLD' ? false : lineOa.showLineOa,
          lineOaUrl: lineOa.lineOaUrl,
          lineOaId: lineOa.lineOaId,
          lineOaQrBytes: billEntity == 'PERSONAL_OLD' ? null : lineOa.lineOaQrBytes,
          billEntity: billEntity,
          customBillNo: customBillNo,
        );
      } else {
        final isContinuous = pageFormat.width > 200 * PdfPageFormat.mm;
        final finalPageFormat = isContinuous
            ? PdfPageFormat(
                9.0 * PdfPageFormat.inch,
                5.5 * PdfPageFormat.inch,
                marginLeft: 0.5 * PdfPageFormat.cm,
                marginRight: 2.50 * PdfPageFormat.cm,
                marginTop: 0.8 * PdfPageFormat.cm,
                marginBottom: 0.8 * PdfPageFormat.cm,
              )
            : pageFormat;

        final isA4 = pageFormat == PdfPageFormat.a4;
        bytes = await DeliveryNotePdf.generate(
          orderId: orderId,
          items: items,
          customer: validCustomer,
          discount: discount,
          shopInfo: effectiveShopInfo,
          remark: cleanRemark,
          pageFormat: finalPageFormat,
          documentTitleTh: billEntity == 'PERSONAL_OLD' ? 'บิลเงินสด / ใบรับเงิน' : (isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน'),
          documentTitleEn: billEntity == 'PERSONAL_OLD' ? 'บิลเงินสด / ใบรับเงิน' : (isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน'),
          signatureLabel: 'ผู้รับเงิน',
          useShippingAddress: false,
          shopLogoBytes: shopLogoBytes,
        );

        await PrintCoreService.printDocument(
          bytes: bytes,
          docName: 'Receipt_$orderId',
          format: finalPageFormat,
          printer: printer,
          isPreview: isPreview,
        );
        return;
      }

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: 'Receipt_$orderId',
        format: pageFormat,
        printer: printer,
        isPreview: isPreview,
      );
    } catch (e, stack) {
      debugPrint('❌ printReceipt Error: $e\n$stack');
      AlertService.show(message: 'พิมพ์ใบเสร็จไม่สำเร็จ: ${e.toString()}', type: 'error');
    }
  }

  static Future<Uint8List?> captureReceiptImage({
    required int orderId,
    required List<OrderItem> items,
    required double total,
    required double grandTotal,
    required double received,
    required double change,
    List<PaymentRecord>? payments,
    Customer? customer,
    String? cashierName,
    String billEntity = 'COMPANY',
    String? customBillNo,
  }) async {
    try {
      final validCustomer = await PrintDataHelper.refreshCustomer(customer);
      final pageFormat = await PrintSettingsHelper.getCashPageFormat();
      final shopInfo = await PrintDataHelper.getShopInfo();
      final effectiveShopInfo = billEntity == 'PERSONAL_OLD'
          ? shopInfo.copyWith(name: '', shortName: '', address: '', shortAddress: '', phone: '', taxId: '')
          : shopInfo;
      final shopLogoBytes = billEntity == 'PERSONAL_OLD' ? null : await PrintDataHelper.getShopLogoBytes();
      final lineOa = await _getLineOaParams();

      final bytes = await ThermalReceiptPdf.generate(
        orderId: orderId,
        items: items,
        total: total,
        discount: 0,
        grandTotal: grandTotal,
        received: received,
        change: change,
        payments: payments,
        customer: validCustomer,
        pageFormat: pageFormat,
        shopInfo: effectiveShopInfo,
        cashierName: cashierName,
        shopLogoBytes: shopLogoBytes,
        showLineOa: billEntity == 'PERSONAL_OLD' ? false : lineOa.showLineOa,
        lineOaUrl: lineOa.lineOaUrl,
        lineOaId: lineOa.lineOaId,
        lineOaQrBytes: billEntity == 'PERSONAL_OLD' ? null : lineOa.lineOaQrBytes,
        billEntity: billEntity,
        customBillNo: customBillNo,
      );

      await for (final page in Printing.raster(bytes, pages: [0], dpi: 120)) {
        return await page.toPng();
      }
      return null;
    } catch (e) {
      debugPrint('❌ captureReceiptImage Error: $e');
      return null;
    }
  }

  static Future<void> printDebtPayment({
    required int transactionId,
    required Customer customer,
    required double amount,
    required DateTime date,
    String? paperSizeOverride,
  }) async {
    try {
      Printer? printer = await PrintSettingsHelper.getPrinterBySettingKey(PrintSettingsHelper.keyCashPrinter) ??
          await PrintSettingsHelper.getPrinterBySettingKey(PrintSettingsHelper.keyCashBillPrinter);

      if (printer == null) {
        debugPrint('⚠️ ไม่พบการตั้งค่าเครื่องพิมพ์สำหรับการชำระหนี้ ข้ามการพิมพ์');
        return;
      }

      final validCustomer = await PrintDataHelper.refreshCustomer(customer);
      final PdfPageFormat format = await PrintSettingsHelper.getCashPageFormat();
      final shopInfo = await PrintDataHelper.getShopInfo();
      final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
      final bool isThermal = format.width < 270;

      final dummyItem = OrderItem(
        productId: 0,
        productName: 'ชำระหนี้ (Debt Payment)',
        price: Decimal.parse(amount.toString()),
        quantity: Decimal.one,
        total: Decimal.parse(amount.toString()),
      );

      Uint8List bytes;
      if (isThermal) {
        final lineOa = await _getLineOaParams();
        bytes = await ThermalReceiptPdf.generate(
          orderId: transactionId,
          items: [dummyItem],
          total: amount,
          discount: 0,
          grandTotal: amount,
          received: amount,
          change: 0,
          pageFormat: format,
          shopInfo: shopInfo,
          cashierName: 'Admin',
          shopLogoBytes: shopLogoBytes,
          showLineOa: lineOa.showLineOa,
          lineOaUrl: lineOa.lineOaUrl,
          lineOaId: lineOa.lineOaId,
          lineOaQrBytes: lineOa.lineOaQrBytes,
        );
      } else {
        final isContinuous = format.width > 200 * PdfPageFormat.mm;
        final finalPageFormat = isContinuous
            ? PdfPageFormat(
                9.0 * PdfPageFormat.inch,
                5.5 * PdfPageFormat.inch,
                marginLeft: 0.5 * PdfPageFormat.cm,
                marginRight: 2.50 * PdfPageFormat.cm,
                marginTop: 0.8 * PdfPageFormat.cm,
                marginBottom: 0.8 * PdfPageFormat.cm,
              )
            : format;

        final isA4 = format == PdfPageFormat.a4;
        bytes = await DeliveryNotePdf.generate(
          orderId: transactionId,
          items: [dummyItem],
          customer: validCustomer,
          discount: 0,
          shopInfo: shopInfo,
          pageFormat: finalPageFormat,
          documentTitleTh: isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน',
          documentTitleEn: isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน',
          signatureLabel: 'ผู้รับเงิน',
          useShippingAddress: false,
          shopLogoBytes: shopLogoBytes,
        );

        await PrintCoreService.printDocument(
          bytes: bytes,
          docName: 'DebtReceipt_$transactionId',
          format: finalPageFormat,
          printer: printer,
          isPreview: false,
        );
        return;
      }

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: 'DebtReceipt_$transactionId',
        format: format,
        printer: printer,
        isPreview: false,
      );
    } catch (e) {
      debugPrint('❌ printDebtPayment Error: $e');
    }
  }

  static Future<void> printBill({
    required int orderId,
    required List<OrderItem> items,
    required Customer? customer,
    required double discount,
    required double grandTotal,
    required double received,
    required double change,
    required String paymentMethod,
    bool isReprint = false,
    String billEntity = 'COMPANY',
    String? customBillNo,
  }) async {
    try {
      Printer? printer = await PrintSettingsHelper.getPrinterBySettingKey(PrintSettingsHelper.keyCashBillPrinter) ??
          await PrintSettingsHelper.getPrinterBySettingKey(PrintSettingsHelper.keyCashPrinter);

      if (printer == null) {
        debugPrint('⚠️ ไม่พบการตั้งค่าเครื่องพิมพ์บิล ข้ามการพิมพ์');
        return;
      }

      final validCustomer = await PrintDataHelper.refreshCustomer(customer);
      final PdfPageFormat format = await PrintSettingsHelper.getCashPageFormat();
      final shopInfo = await PrintDataHelper.getShopInfo();
      final effectiveShopInfo = billEntity == 'PERSONAL_OLD'
          ? shopInfo.copyWith(name: '', shortName: '', address: '', shortAddress: '', phone: '', taxId: '')
          : shopInfo;
      final shopLogoBytes = billEntity == 'PERSONAL_OLD' ? null : await PrintDataHelper.getShopLogoBytes();
      final bool isThermal = format.width < 270;

      Uint8List bytes;
      if (isThermal) {
        final lineOa = await _getLineOaParams();
        bytes = await ThermalReceiptPdf.generate(
          orderId: orderId,
          items: items,
          total: grandTotal,
          discount: discount,
          grandTotal: grandTotal,
          received: received,
          change: change,
          pageFormat: format,
          shopInfo: effectiveShopInfo,
          cashierName: 'Admin',
          shopLogoBytes: shopLogoBytes,
          showLineOa: billEntity == 'PERSONAL_OLD' ? false : lineOa.showLineOa,
          lineOaUrl: lineOa.lineOaUrl,
          lineOaId: lineOa.lineOaId,
          lineOaQrBytes: billEntity == 'PERSONAL_OLD' ? null : lineOa.lineOaQrBytes,
          billEntity: billEntity,
          customBillNo: customBillNo,
        );
      } else {
        final isContinuous = format.width > 200 * PdfPageFormat.mm;
        final finalPageFormat = isContinuous
            ? PdfPageFormat(
                9.0 * PdfPageFormat.inch,
                5.5 * PdfPageFormat.inch,
                marginLeft: 0.5 * PdfPageFormat.cm,
                marginRight: 2.50 * PdfPageFormat.cm,
                marginTop: 0.8 * PdfPageFormat.cm,
                marginBottom: 0.8 * PdfPageFormat.cm,
              )
            : format;

        final isA4 = format == PdfPageFormat.a4;
        bytes = await DeliveryNotePdf.generate(
          orderId: orderId,
          items: items,
          customer: validCustomer,
          discount: discount,
          shopInfo: effectiveShopInfo,
          pageFormat: finalPageFormat,
          documentTitleTh: billEntity == 'PERSONAL_OLD' ? 'บิลเงินสด / ใบรับเงิน' : (isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน'),
          documentTitleEn: billEntity == 'PERSONAL_OLD' ? 'บิลเงินสด / ใบรับเงิน' : (isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน'),
          signatureLabel: 'ผู้รับเงิน',
          useShippingAddress: false,
          shopLogoBytes: shopLogoBytes,
        );

        await PrintCoreService.printDocument(
          bytes: bytes,
          docName: 'Bill_$orderId',
          format: finalPageFormat,
          printer: printer,
          isPreview: false,
        );
        return;
      }

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: 'Bill_$orderId',
        format: format,
        printer: printer,
        isPreview: false,
      );
    } catch (e) {
      debugPrint('❌ printBill Error: $e');
    }
  }

  static Future<Uint8List> testReceiptPreview(String paperSize) async {
    PdfPageFormat format;
    if (paperSize == 'A4') {
      format = PdfPageFormat.a4;
    } else if (paperSize == 'A5') {
      format = PdfPageFormat.a5;
    } else if (paperSize == 'Continuous') {
      format = PrintSettingsHelper.customA5;
    } else if (paperSize == '58mm') {
      format = PdfPageFormat(
        57 * PdfPageFormat.mm,
        double.infinity,
        marginAll: 2 * PdfPageFormat.mm,
      );
    } else if (paperSize == '80mm') {
      format = PdfPageFormat(
        71 * PdfPageFormat.mm,
        double.infinity,
        marginAll: 0,
        marginTop: 2 * PdfPageFormat.mm,
        marginBottom: 2 * PdfPageFormat.mm,
      );
    } else {
      format = await PrintSettingsHelper.getCashPageFormat();
    }

    final shopInfo = await PrintDataHelper.getShopInfo();
    final dummyItems = [
      OrderItem(
          productId: 1,
          productName: 'สินค้าทดสอบ 1',
          price: Decimal.fromInt(100),
          quantity: Decimal.fromInt(2),
          total: Decimal.fromInt(200)),
    ];

    final bool isThermal = format.width < 270;

    if (isThermal) {
      final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
      final lineOa = await _getLineOaParams();
      return ThermalReceiptPdf.generate(
        orderId: 99999,
        items: dummyItems,
        total: 200,
        discount: 0,
        grandTotal: 200,
        received: 200,
        change: 0,
        pageFormat: format,
        shopInfo: shopInfo,
        shopLogoBytes: shopLogoBytes,
        showLineOa: lineOa.showLineOa,
        lineOaUrl: lineOa.lineOaUrl,
        lineOaId: lineOa.lineOaId,
        lineOaQrBytes: lineOa.lineOaQrBytes,
      );
    } else {
      final customer = Customer(
        id: 1,
        firstName: 'ลูกค้า',
        lastName: 'ทดสอบ',
        address: '99/99 หมู่ 1 ต.ทดสอบ อ.เมือง จ.กรุงเทพ 10000',
        phone: '081-234-5678',
        memberCode: 'MEM001',
        currentPoints: 0,
      );

      final isContinuous = format.width > 200 * PdfPageFormat.mm;
      final finalPageFormat = isContinuous
          ? PdfPageFormat(
              9.0 * PdfPageFormat.inch,
              5.5 * PdfPageFormat.inch,
              marginLeft: 0.5 * PdfPageFormat.cm,
              marginRight: 2.50 * PdfPageFormat.cm,
              marginTop: 0.8 * PdfPageFormat.cm,
              marginBottom: 0.8 * PdfPageFormat.cm,
            )
          : format;

      final isA4 = format == PdfPageFormat.a4;
      final shopLogoBytes = await PrintDataHelper.getShopLogoBytes();
      return DeliveryNotePdf.generate(
        orderId: 99999,
        items: dummyItems,
        customer: customer,
        discount: 0,
        shopInfo: shopInfo,
        pageFormat: finalPageFormat,
        showRuler: true,
        documentTitleTh: isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน',
        documentTitleEn: isA4 ? 'บิลเงินสด' : 'ใบเสร็จรับเงิน',
        signatureLabel: 'ผู้รับเงิน',
        useShippingAddress: false,
        shopLogoBytes: shopLogoBytes,
      );
    }
  }

  static Future<void> testReceipt(Printer? printer, String paperSize, bool isPreview) async {
    final bytes = await testReceiptPreview(paperSize);
    PdfPageFormat format;
    if (paperSize == 'A4') {
      format = PdfPageFormat.a4;
    } else if (paperSize == 'A5') {
      format = PdfPageFormat.a5;
    } else if (paperSize == 'Continuous') {
      format = PrintSettingsHelper.customA5;
    } else if (paperSize == '58mm') {
      format = PdfPageFormat(
        57 * PdfPageFormat.mm,
        double.infinity,
        marginAll: 2 * PdfPageFormat.mm,
      );
    } else if (paperSize == '80mm') {
      format = PdfPageFormat(
        72 * PdfPageFormat.mm,
        double.infinity,
        marginAll: 1 * PdfPageFormat.mm,
      );
    } else {
      format = await PrintSettingsHelper.getCashPageFormat();
    }

    final isContinuous = format.width > 200 * PdfPageFormat.mm;
    final finalPageFormat = isContinuous
        ? PdfPageFormat(
            9.0 * PdfPageFormat.inch,
            5.5 * PdfPageFormat.inch,
            marginLeft: 0.5 * PdfPageFormat.cm,
            marginRight: 2.50 * PdfPageFormat.cm,
            marginTop: 0.8 * PdfPageFormat.cm,
            marginBottom: 0.8 * PdfPageFormat.cm,
          )
        : format;

    await PrintCoreService.printDocument(
        bytes: bytes,
        printer: printer,
        docName: 'Test_Receipt',
        format: finalPageFormat,
        isPreview: isPreview);
  }
}
