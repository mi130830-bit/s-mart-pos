import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import '../services/mysql_service.dart';

/// â•”â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•—
/// â•‘  AccountingExportService â€” Phase 1                                      â•‘
/// â•‘  à¸œà¸¥à¸´à¸•à¹„à¸Ÿà¸¥à¹Œ Excel 6 à¸£à¸²à¸¢à¸à¸²à¸£ + ZIP à¸ªà¹ˆà¸‡à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹ƒà¸™à¸„à¸¥à¸´à¸à¹€à¸”à¸µà¸¢à¸§            â•‘
/// â•‘  à¸­à¸­à¸à¹à¸šà¸šà¸•à¸²à¸¡à¸›à¸£à¸°à¸¡à¸§à¸¥à¸£à¸±à¸©à¸Žà¸²à¸à¸£: à¸¡.87 (VAT Report + Stock Card) &              â•‘
/// â•‘  à¸¡à¸²à¸•à¸£à¸à¸²à¸™à¸—à¸µà¹ˆà¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µ Express/PEAK/FlowAccount à¸£à¸±à¸šà¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µ          â•‘
/// â•šâ•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
class AccountingExportService {
  final MySQLService _db;

  AccountingExportService({MySQLService? db}) : _db = db ?? MySQLService();

  final _nf = NumberFormat('#,##0.00');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  final _fileDateFmt = DateFormat('yyyy-MM');

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸŽ¯ MASTER METHOD: à¸ªà¸£à¹‰à¸²à¸‡ ZIP à¸šà¸£à¸£à¸ˆà¸¸ Excel à¸—à¸¸à¸à¸«à¸¡à¸§à¸”à¹ƒà¸™à¸„à¸£à¸±à¹‰à¸‡à¹€à¸”à¸µà¸¢à¸§
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> exportMonthlyAccountingPack(
      DateTime start, DateTime end) async {
    try {
      if (!_db.isConnected()) await _db.connect();
      final label = _fileDateFmt.format(start);

      // à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œ Excel à¸—à¸¸à¸à¸£à¸²à¸¢à¸à¸²à¸£à¹à¸šà¸š Parallel à¸ªà¸¹à¸‡à¸ªà¸¸à¸”
      final results = await Future.wait([
        _buildSalesTaxReport(start, end),       // 01_VAT_Sales
        _buildPurchaseTaxReport(start, end),    // 02_VAT_Purchase
        _buildStockCardReport(start, end),      // 03_Stock_Card_Sec87
        _buildEndingInventoryReport(end),       // 04_Ending_Inventory
        _buildSalesPaymentReconReport(start, end), // 05_Sales_Recon
        _buildArAgingReport(end),              // 06_AR_Aging
      ]);

      final filenames = [
        '01_VAT_Sales_Tax_Report_$label.xlsx',
        '02_VAT_Purchase_Tax_Report_$label.xlsx',
        '03_Stock_Card_Movement_Sec87_$label.xlsx',
        '04_Ending_Inventory_Valuation_$label.xlsx',
        '05_Sales_Payment_Recon_$label.xlsx',
        '06_AR_Aging_Report_$label.xlsx',
      ];

      // à¸šà¸µà¸šà¸­à¸±à¸”à¹€à¸›à¹‡à¸™ ZIP à¹€à¸”à¸µà¸¢à¸§
      final dir = await getApplicationDocumentsDirectory();
      final zipPath =
          '${dir.path}/Accounting_Pack_$label.zip';
      final encoder = ZipFileEncoder();
      encoder.create(zipPath);

      for (int i = 0; i < results.length; i++) {
        if (results[i] != null) {
          encoder.addFile(results[i]!, filenames[i]);
        }
      }
      encoder.close();

      // Cleanup temp excel files
      for (final f in results) {
        try { f?.deleteSync(); } catch (_) {}
      }

      return File(zipPath);
    } catch (e, st) {
      debugPrint('âŒ [AccountingExport] exportMonthlyAccountingPack: $e\n$st');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 1. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢ (Sales VAT Report) â€” à¸¡.87(1)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: à¸šà¸´à¸¥à¸—à¸¸à¸à¹ƒà¸šà¸—à¸µà¹ˆà¸¡à¸µà¸à¸²à¸£à¸­à¸­à¸ VAT à¹ƒà¸™à¸Šà¹ˆà¸§à¸‡à¹€à¸”à¸·à¸­à¸™
  //    à¸„à¸­à¸¥à¸±à¸¡à¸™à¹Œ: à¸§à¸±à¸™à¸—à¸µà¹ˆ, à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸à¸³à¸à¸±à¸š, à¸Šà¸·à¹ˆà¸­à¸¥à¸¹à¸à¸„à¹‰à¸², à¹€à¸¥à¸‚ 13 à¸«à¸¥à¸±à¸, à¸ªà¸²à¸‚à¸²,
  //             à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸à¹ˆà¸­à¸™VAT, VAT 7%, à¸¢à¸­à¸”à¸£à¸§à¸¡
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildSalesTaxReportPublic(DateTime start, DateTime end) =>
      _buildSalesTaxReport(start, end);

  Future<File?> _buildSalesTaxReport(DateTime start, DateTime end) async {
    try {
      // à¸”à¸¶à¸‡à¸ˆà¸²à¸ tax_invoices (à¹ƒà¸šà¸à¸³à¸à¸±à¸šà¹€à¸•à¹‡à¸¡à¸£à¸¹à¸›) + orders à¸—à¸±à¹ˆà¸§à¹„à¸›
      final rows = await _db.query('''
        SELECT 
          ti.createdAt AS invoiceDate,
          ti.invoice_number AS invoiceNo,
          ti.customer_name AS customerName,
          COALESCE(ti.customer_tax_id, '') AS customerTaxId,
          COALESCE(ti.customer_branch, 'à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¹ƒà¸«à¸à¹ˆ') AS customerBranch,
          ti.total_before_vat AS netAmount,
          ti.vat_amount AS vatAmount,
          ti.grand_total AS grandTotal,
          'à¹ƒà¸šà¸à¸³à¸à¸±à¸šà¹€à¸•à¹‡à¸¡à¸£à¸¹à¸›' AS docType
        FROM tax_invoices ti
        WHERE ti.createdAt BETWEEN :start AND :end
          AND ti.is_cancelled = 0
        UNION ALL
        SELECT
          o.createdAt AS invoiceDate,
          CONCAT('ABB-', LPAD(o.id, 6, '0')) AS invoiceNo,
          COALESCE(c.firstName, 'à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹ˆà¸§à¹„à¸›') AS customerName,
          COALESCE(c.taxId, '') AS customerTaxId,
          'N/A' AS customerBranch,
          ROUND(o.grandTotal / 1.07, 2) AS netAmount,
          ROUND(o.grandTotal - (o.grandTotal / 1.07), 2) AS vatAmount,
          o.grandTotal AS grandTotal,
          'à¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸¢à¹ˆà¸­ (ABB)' AS docType
        FROM `order` o
        LEFT JOIN customer c ON o.customerId = c.id
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'PAID')
          AND o.id NOT IN (SELECT orderId FROM tax_invoices WHERE orderId IS NOT NULL AND is_cancelled = 0)
        ORDER BY invoiceDate ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢'];
      _removeDefaultSheet(excel);

      // Header row â€” à¸ªà¹„à¸•à¸¥à¹Œà¹„à¸—à¸¢à¸šà¸±à¸à¸Šà¸µ
      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸§à¸±à¸™à¸—à¸µà¹ˆ', 'à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸ à¸²à¸©à¸µ', 'à¸›à¸£à¸°à¹€à¸ à¸—à¹€à¸­à¸à¸ªà¸²à¸£',
        'à¸Šà¸·à¹ˆà¸­à¸¥à¸¹à¸à¸„à¹‰à¸² / à¸œà¸¹à¹‰à¸‹à¸·à¹‰à¸­', 'à¹€à¸¥à¸‚à¸›à¸£à¸°à¸ˆà¸³à¸•à¸±à¸§à¸œà¸¹à¹‰à¹€à¸ªà¸µà¸¢à¸ à¸²à¸©à¸µ 13 à¸«à¸¥à¸±à¸',
        'à¸ªà¸²à¸‚à¸²', 'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸´à¸™à¸„à¹‰à¸²à¸à¹ˆà¸­à¸™ VAT (à¸šà¸²à¸—)',
        'à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ 7% (à¸šà¸²à¸—)', 'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™ (à¸šà¸²à¸—)',
      ]);

      double sumNet = 0, sumVat = 0, sumTotal = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final net = _toDouble(r['netAmount']);
        final vat = _toDouble(r['vatAmount']);
        final total = _toDouble(r['grandTotal']);
        sumNet += net;
        sumVat += vat;
        sumTotal += total;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(r['invoiceDate'])),
          TextCellValue(r['invoiceNo']?.toString() ?? ''),
          TextCellValue(r['docType']?.toString() ?? ''),
          TextCellValue(r['customerName']?.toString() ?? 'à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸±à¹ˆà¸§à¹„à¸›'),
          TextCellValue(r['customerTaxId']?.toString() ?? ''),
          TextCellValue(r['customerBranch']?.toString() ?? ''),
          TextCellValue(_nf.format(net)),
          TextCellValue(_nf.format(vat)),
          TextCellValue(_nf.format(total)),
        ]);
      }

      // à¹à¸–à¸§à¸œà¸¥à¸£à¸§à¸¡ (à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¸•à¹‰à¸­à¸‡à¸à¸²à¸£)
      _writeSumRow(sheet, rows.length + 2,
          ['', '', '', '', '', '', 'à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™', _nf.format(sumNet), _nf.format(sumVat), _nf.format(sumTotal)]);

      return await _saveExcel(excel, 'tmp_vat_sales');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildSalesTaxReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 2. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­ (Purchase VAT Report) â€” à¸¡.87(2)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: PO à¸—à¸¸à¸à¹ƒà¸šà¸—à¸µà¹ˆà¸¡à¸µà¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸ à¸²à¸©à¸µà¸ˆà¸²à¸à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ
  //    à¸„à¸­à¸¥à¸±à¸¡à¸™à¹Œ: à¸§à¸±à¸™à¸—à¸µà¹ˆ, à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸œà¸¹à¹‰à¸‚à¸²à¸¢, à¸Šà¸·à¹ˆà¸­à¸œà¸¹à¹‰à¸‚à¸²à¸¢, à¹€à¸¥à¸‚ 13 à¸«à¸¥à¸±à¸,
  //             à¹€à¸¥à¸‚ PO à¸ à¸²à¸¢à¹ƒà¸™, à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸´à¸™à¸„à¹‰à¸², VAT 7%, à¸¢à¸­à¸”à¸£à¸§à¸¡
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildPurchaseTaxReportPublic(DateTime start, DateTime end) =>
      _buildPurchaseTaxReport(start, end);

  Future<File?> _buildPurchaseTaxReport(DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          po.createdAt AS poDate,
          COALESCE(po.supplierInvoiceNo, '') AS supplierInvoiceNo,
          s.name AS supplierName,
          COALESCE(s.taxId, '') AS supplierTaxId,
          COALESCE(s.taxBranch, '') AS supplierBranch,
          COALESCE(po.documentNo, CONCAT('PO-', LPAD(po.id, 5, '0'))) AS internalPoNo,
          po.totalAmount AS netAmount,
          ROUND(po.totalAmount * 0.07, 2) AS vatAmount,
          ROUND(po.totalAmount * 1.07, 2) AS grandTotal
        FROM purchase_order po
        LEFT JOIN supplier s ON po.supplierId = s.id
        WHERE po.createdAt BETWEEN :start AND :end
          AND po.status NOT IN ('CANCELLED')
        ORDER BY po.createdAt ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­'];
      _removeDefaultSheet(excel);

      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸§à¸±à¸™à¸—à¸µà¹ˆà¸•à¸²à¸¡à¹ƒà¸šà¸à¸³à¸à¸±à¸š', 'à¹€à¸¥à¸‚à¸—à¸µà¹ˆà¹ƒà¸šà¸à¸³à¸à¸±à¸šà¸ à¸²à¸©à¸µà¸œà¸¹à¹‰à¸‚à¸²à¸¢',
        'à¸Šà¸·à¹ˆà¸­à¸œà¸¹à¹‰à¸‚à¸²à¸¢ / à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ', 'à¹€à¸¥à¸‚à¸›à¸£à¸°à¸ˆà¸³à¸•à¸±à¸§à¸œà¸¹à¹‰à¹€à¸ªà¸µà¸¢à¸ à¸²à¸©à¸µ 13 à¸«à¸¥à¸±à¸',
        'à¸ªà¸²à¸‚à¸²à¸œà¸¹à¹‰à¸‚à¸²à¸¢', 'à¹€à¸¥à¸‚à¸—à¸µà¹ˆ PO à¸ à¸²à¸¢à¹ƒà¸™à¸£à¹‰à¸²à¸™',
        'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸´à¸™à¸„à¹‰à¸² (à¸šà¸²à¸—)', 'à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­ VAT 7% (à¸šà¸²à¸—)', 'à¸¢à¸­à¸”à¸£à¸§à¸¡ (à¸šà¸²à¸—)',
        'à¸«à¸¡à¸²à¸¢à¹€à¸«à¸•à¸¸',
      ]);

      double sumNet = 0, sumVat = 0, sumTotal = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final net = _toDouble(r['netAmount']);
        final vat = _toDouble(r['vatAmount']);
        final total = _toDouble(r['grandTotal']);
        sumNet += net;
        sumVat += vat;
        sumTotal += total;

        final noInvoice = (r['supplierInvoiceNo']?.toString() ?? '').isEmpty;
        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(r['poDate'])),
          TextCellValue(r['supplierInvoiceNo']?.toString() ?? ''),
          TextCellValue(r['supplierName']?.toString() ?? ''),
          TextCellValue(r['supplierTaxId']?.toString() ?? ''),
          TextCellValue(r['supplierBranch']?.toString() ?? ''),
          TextCellValue(r['internalPoNo']?.toString() ?? ''),
          TextCellValue(_nf.format(net)),
          TextCellValue(_nf.format(vat)),
          TextCellValue(_nf.format(total)),
          TextCellValue(noInvoice ? 'âš ï¸ à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸¡à¸µà¹€à¸¥à¸‚à¹ƒà¸šà¸à¸³à¸à¸±à¸š' : ''),
        ]);
      }

      _writeSumRow(sheet, rows.length + 2, [
        '', '', '', '', '', '', 'à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™',
        _nf.format(sumNet), _nf.format(sumVat), _nf.format(sumTotal), ''
      ]);

      return await _saveExcel(excel, 'tmp_vat_purchase');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildPurchaseTaxReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 3. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ªà¸´à¸™à¸„à¹‰à¸²à¹à¸¥à¸°à¸§à¸±à¸•à¸–à¸¸à¸”à¸´à¸š (Stock Card / Movement) â€” à¸¡.87(3)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: à¸„à¸§à¸²à¸¡à¹€à¸„à¸¥à¸·à¹ˆà¸­à¸™à¹„à¸«à¸§à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸¸à¸à¸£à¸²à¸¢à¸à¸²à¸£à¹ƒà¸™à¸Šà¹ˆà¸§à¸‡à¹€à¸”à¸·à¸­à¸™
  //    à¸„à¸­à¸¥à¸±à¸¡à¸™à¹Œ: à¸£à¸«à¸±à¸ª, à¸Šà¸·à¹ˆà¸­, à¸«à¸™à¹ˆà¸§à¸¢, à¸¢à¸­à¸”à¸¢à¸à¸¡à¸², à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²(PO), à¸‚à¸²à¸¢à¸­à¸­à¸, à¸›à¸£à¸±à¸šà¸›à¸£à¸¸à¸‡, à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildStockCardReportPublic(DateTime start, DateTime end) =>
      _buildStockCardReport(start, end);

  Future<File?> _buildStockCardReport(DateTime start, DateTime end) async {
    try {
      // à¸”à¸¶à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸¡à¸µà¸à¸²à¸£à¹€à¸„à¸¥à¸·à¹ˆà¸­à¸™à¹„à¸«à¸§à¹ƒà¸™à¸Šà¹ˆà¸§à¸‡à¹€à¸”à¸·à¸­à¸™
      final rows = await _db.query('''
        SELECT
          p.id AS productId,
          p.code AS productCode,
          p.name AS productName,
          COALESCE(u.name, '-') AS unitName,
          COALESCE(
            (SELECT SUM(sl2.quantityChange)
             FROM stockledger sl2
             WHERE sl2.productId = p.id
               AND sl2.createdAt < :start), 0
          ) AS openingQty,
          COALESCE(
            (SELECT SUM(sl3.quantityChange)
             FROM stockledger sl3
             WHERE sl3.productId = p.id
               AND sl3.transactionType IN ('RECEIVE', 'PURCHASE', 'PO_RECEIVE')
               AND sl3.createdAt BETWEEN :start AND :end), 0
          ) AS receivedQty,
          COALESCE(
            (SELECT ABS(SUM(sl4.quantityChange))
             FROM stockledger sl4
             WHERE sl4.productId = p.id
               AND sl4.transactionType IN ('SALE', 'SELL')
               AND sl4.createdAt BETWEEN :start AND :end), 0
          ) AS soldQty,
          COALESCE(
            (SELECT SUM(sl5.quantityChange)
             FROM stockledger sl5
             WHERE sl5.productId = p.id
               AND sl5.transactionType IN ('ADJUST', 'ADJUSTMENT', 'MANUAL')
               AND sl5.createdAt BETWEEN :start AND :end), 0
          ) AS adjustQty,
          p.stockQuantity AS currentStock,
          p.costPrice AS costPerUnit
        FROM product p
        LEFT JOIN unit u ON p.unitId = u.id
        WHERE p.isActive = 1
          AND p.trackStock = 1
          AND EXISTS (
            SELECT 1 FROM stockledger sl
            WHERE sl.productId = p.id
              AND sl.createdAt BETWEEN :start AND :end
          )
        ORDER BY p.name ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['Stock Card à¸¡.87'];
      _removeDefaultSheet(excel);

      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸£à¸«à¸±à¸ªà¸ªà¸´à¸™à¸„à¹‰à¸²', 'à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²', 'à¸«à¸™à¹ˆà¸§à¸¢à¸™à¸±à¸š',
        'à¸¢à¸­à¸”à¸¢à¸à¸¡à¸² (à¸•à¹‰à¸™à¸‡à¸§à¸”)', 'à¸£à¸±à¸šà¹€à¸‚à¹‰à¸² (à¸ˆà¸²à¸ PO)',
        'à¸‚à¸²à¸¢à¸­à¸­à¸ (à¸ˆà¸²à¸à¸šà¸´à¸¥ POS)', 'à¸›à¸£à¸±à¸šà¸›à¸£à¸¸à¸‡à¸ªà¸•à¹‡à¸­à¸',
        'à¸¢à¸­à¸”à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¸¢à¸à¹„à¸› (à¸ªà¸´à¹‰à¸™à¸‡à¸§à¸”)', 'à¸£à¸²à¸„à¸²à¸—à¸¸à¸™/à¸«à¸™à¹ˆà¸§à¸¢',
        'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­ (à¸šà¸²à¸—)',
      ]);

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final opening = _toDouble(r['openingQty']);
        final received = _toDouble(r['receivedQty']);
        final sold = _toDouble(r['soldQty']);
        final adjust = _toDouble(r['adjustQty']);
        final closing = opening + received - sold + adjust;
        final cost = _toDouble(r['costPerUnit']);
        final totalVal = closing * cost;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['productCode']?.toString() ?? ''),
          TextCellValue(r['productName']?.toString() ?? ''),
          TextCellValue(r['unitName']?.toString() ?? '-'),
          TextCellValue(_nf.format(opening)),
          TextCellValue(_nf.format(received)),
          TextCellValue(_nf.format(sold)),
          TextCellValue(_nf.format(adjust)),
          TextCellValue(_nf.format(closing)),
          TextCellValue(_nf.format(cost)),
          TextCellValue(_nf.format(totalVal)),
        ]);
      }

      return await _saveExcel(excel, 'tmp_stock_card');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildStockCardReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 4. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ªà¸£à¸¸à¸›à¸ªà¸´à¸™à¸„à¹‰à¸²à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¸ªà¸´à¹‰à¸™à¸‡à¸§à¸” (Ending Inventory)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸•à¹‡à¸­à¸à¸£à¸§à¸¡ à¸“ à¸§à¸±à¸™à¸ªà¸´à¹‰à¸™à¹€à¸”à¸·à¸­à¸™/à¸›à¸µ à¸ªà¸³à¸«à¸£à¸±à¸šà¸›à¸´à¸”à¸‡à¸š
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildEndingInventoryReportPublic(DateTime asOf) =>
      _buildEndingInventoryReport(asOf);

  Future<File?> _buildEndingInventoryReport(DateTime asOf) async {
    try {
      final generatedAt = DateTime.now();
      final rows = await _db.query('''
        SELECT
          p.id, p.code, p.name,
          COALESCE(u.name, '-') AS unitName,
          p.stockQuantity AS qtyOnHand,
          p.costPrice AS costPerUnit,
          ROUND(p.stockQuantity * p.costPrice, 2) AS totalValue
        FROM product p
        LEFT JOIN unit u ON p.unitId = u.id
        WHERE p.isActive = 1
          AND p.trackStock = 1
          AND p.stockQuantity > 0
          AND p.deletedAt IS NULL
          AND NOT EXISTS (
            SELECT 1 FROM product_components pc
            WHERE pc.parent_product_id = p.id
          )
        ORDER BY p.name ASC
      ''', {});

      final excel = Excel.createExcel();
      final sheet = excel['à¸ªà¸´à¸™à¸„à¹‰à¸²à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¸ªà¸´à¹‰à¸™à¸‡à¸§à¸”'];
      _removeDefaultSheet(excel);

      final asOfLabel = _dateFmt.format(asOf);
      final generatedLabel = DateFormat('dd/MM/yyyy HH:mm:ss').format(generatedAt);
      sheet.appendRow([TextCellValue(
        'มูลค่าสินค้าคงเหลือตามฐานข้อมูล (สร้างรายงาน $generatedLabel / วันสิ้นงวดที่เลือก $asOfLabel)',
      )]);
      sheet.appendRow([TextCellValue(
        'ข้อมูลนี้คือยอดปัจจุบัน ณ เวลาสร้างรายงาน ไม่ใช่ยอดย้อนหลัง ณ วันสิ้นงวดที่เลือก',
      )]);
      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸£à¸«à¸±à¸ªà¸ªà¸´à¸™à¸„à¹‰à¸²', 'à¸Šà¸·à¹ˆà¸­à¸ªà¸´à¸™à¸„à¹‰à¸²', 'à¸«à¸™à¹ˆà¸§à¸¢à¸™à¸±à¸š',
        'à¸ˆà¸³à¸™à¸§à¸™à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¸ˆà¸£à¸´à¸‡', 'à¸£à¸²à¸„à¸²à¸—à¸¸à¸™à¸•à¹ˆà¸­à¸«à¸™à¹ˆà¸§à¸¢ (à¸šà¸²à¸—)',
        'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸•à¹‡à¸­à¸à¸£à¸§à¸¡ (à¸šà¸²à¸—)', 'à¸§à¸´à¸˜à¸µà¸•à¸µà¸£à¸²à¸„à¸²',
      ]);

      double grandTotal = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final qty = _toDouble(r['qtyOnHand']);
        final cost = _toDouble(r['costPerUnit']);
        final val = qty * cost;
        grandTotal += val;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['code']?.toString() ?? ''),
          TextCellValue(r['name']?.toString() ?? ''),
          TextCellValue(r['unitName']?.toString() ?? '-'),
          TextCellValue(_nf.format(qty)),
          TextCellValue(_nf.format(cost)),
          TextCellValue(_nf.format(val)),
          TextCellValue('ราคาทุนในทะเบียนสินค้า ณ เวลาสร้างรายงาน'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4,
          ['', '', '', '', '', 'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™', _nf.format(grandTotal), '']);

      return await _saveExcel(excel, 'tmp_ending_inventory');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildEndingInventoryReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 5. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸”à¸£à¸²à¸¢à¸£à¸±à¸šà¹à¸¢à¸à¸Šà¹ˆà¸­à¸‡à¸—à¸²à¸‡à¸Šà¸³à¸£à¸° (Payment Reconciliation)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸²à¸¢à¸§à¸±à¸™ à¹à¸¢à¸ Cash / QR-Transfer / Credit / Cheque
  //    à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹ƒà¸Šà¹‰à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸”à¸à¸±à¸š Bank Statement à¸à¸ªà¸´à¸à¸£à¹„à¸—à¸¢
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildSalesPaymentReconReportPublic(DateTime start, DateTime end) =>
      _buildSalesPaymentReconReport(start, end);

  Future<File?> _buildSalesPaymentReconReport(
      DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          DATE(o.createdAt) AS saleDate,
          SUM(CASE WHEN LOWER(o.paymentMethod) LIKE '%cash%' OR LOWER(o.paymentMethod) LIKE '%à¹€à¸‡à¸´à¸™à¸ªà¸”%'
              THEN o.grandTotal ELSE 0 END) AS cashAmount,
          SUM(CASE WHEN LOWER(o.paymentMethod) LIKE '%transfer%' OR LOWER(o.paymentMethod) LIKE '%qr%'
              OR LOWER(o.paymentMethod) LIKE '%promptpay%' OR LOWER(o.paymentMethod) LIKE '%à¹‚à¸­à¸™%'
              THEN o.grandTotal ELSE 0 END) AS transferAmount,
          SUM(CASE WHEN LOWER(o.paymentMethod) LIKE '%credit%' OR LOWER(o.paymentMethod) LIKE '%à¹€à¸Šà¸·à¹ˆà¸­%'
              OR o.status = 'UNPAID'
              THEN o.grandTotal ELSE 0 END) AS creditAmount,
          SUM(CASE WHEN LOWER(o.paymentMethod) LIKE '%cheque%' OR LOWER(o.paymentMethod) LIKE '%à¹€à¸Šà¹‡à¸„%'
              THEN o.grandTotal ELSE 0 END) AS chequeAmount,
          SUM(o.grandTotal) AS dayTotal,
          COUNT(o.id) AS billCount
        FROM `order` o
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'PAID', 'UNPAID')
        GROUP BY DATE(o.createdAt)
        ORDER BY saleDate ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸”à¸£à¸²à¸¢à¸£à¸±à¸š'];
      _removeDefaultSheet(excel);

      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸§à¸±à¸™à¸—à¸µà¹ˆ', 'à¹€à¸‡à¸´à¸™à¸ªà¸” (à¸šà¸²à¸—)',
        'à¹€à¸‡à¸´à¸™à¹‚à¸­à¸™/QR/PromptPay (à¸šà¸²à¸—)', 'à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­/à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸° (à¸šà¸²à¸—)',
        'à¹€à¸Šà¹‡à¸„ (à¸šà¸²à¸—)', 'à¸£à¸§à¸¡à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸²à¸¢à¸§à¸±à¸™ (à¸šà¸²à¸—)', 'à¸ˆà¸³à¸™à¸§à¸™à¸šà¸´à¸¥',
      ]);

      double totCash = 0, totTransfer = 0, totCredit = 0, totCheque = 0, totAll = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final cash = _toDouble(r['cashAmount']);
        final transfer = _toDouble(r['transferAmount']);
        final credit = _toDouble(r['creditAmount']);
        final cheque = _toDouble(r['chequeAmount']);
        final day = _toDouble(r['dayTotal']);
        totCash += cash;
        totTransfer += transfer;
        totCredit += credit;
        totCheque += cheque;
        totAll += day;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(r['saleDate'])),
          TextCellValue(_nf.format(cash)),
          TextCellValue(_nf.format(transfer)),
          TextCellValue(_nf.format(credit)),
          TextCellValue(_nf.format(cheque)),
          TextCellValue(_nf.format(day)),
          TextCellValue(r['billCount']?.toString() ?? '0'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 2, [
        '', 'à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™',
        _nf.format(totCash), _nf.format(totTransfer),
        _nf.format(totCredit), _nf.format(totCheque),
        _nf.format(totAll), '',
      ]);

      return await _saveExcel(excel, 'tmp_sales_recon');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildSalesPaymentReconReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ðŸ“‹ 6. à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡ (AR Aging Report)
  //    à¹€à¸™à¸·à¹‰à¸­à¸«à¸²: à¸¥à¸¹à¸à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸° à¹à¸¢à¸à¸•à¸²à¸¡à¸­à¸²à¸¢à¸¸à¸«à¸™à¸µà¹‰
  //    à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹ƒà¸Šà¹‰à¸šà¸±à¸™à¸—à¸¶à¸à¸šà¸±à¸à¸Šà¸µà¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸à¸²à¸£à¸„à¹‰à¸²
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Future<File?> buildArAgingReportPublic(DateTime asOf) =>
      _buildArAgingReport(asOf);

  Future<File?> _buildArAgingReport(DateTime asOf) async {
    try {
      final rows = await _db.query('''
        SELECT
          c.id AS customerId,
          c.firstName AS customerName,
          c.phone,
          c.memberCode,
          SUM(o.grandTotal - COALESCE(o.received, 0)) AS totalOutstanding,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 0 AND 30
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age0to30,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 31 AND 60
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age31to60,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 61 AND 90
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age61to90,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) > 90
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS ageOver90
        FROM `order` o
        JOIN customer c ON o.customerId = c.id
        WHERE o.status IN ('UNPAID', 'HELD')
          AND (o.grandTotal - COALESCE(o.received, 0)) > 0
          AND o.createdAt <= :asOf
        GROUP BY c.id, c.firstName, c.phone, c.memberCode
        HAVING totalOutstanding > 0
        ORDER BY totalOutstanding DESC
      ''', {'asOf': asOf.toIso8601String()});

      final excel = Excel.createExcel();
      final sheet = excel['à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡ (AR Aging)'];
      _removeDefaultSheet(excel);

      final asOfLabel = _dateFmt.format(asOf);
      sheet.appendRow([TextCellValue('à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡ à¸“ à¸§à¸±à¸™à¸—à¸µà¹ˆ $asOfLabel')]);
      sheet.appendRow([TextCellValue('')]);

      _writeHeader(sheet, [
        'à¸¥à¸³à¸”à¸±à¸š', 'à¸£à¸«à¸±à¸ªà¸ªà¸¡à¸²à¸Šà¸´à¸', 'à¸Šà¸·à¹ˆà¸­à¸¥à¸¹à¸à¸„à¹‰à¸² / à¸œà¸¹à¹‰à¸£à¸±à¸šà¹€à¸«à¸¡à¸²', 'à¹‚à¸—à¸£à¸¨à¸±à¸žà¸—à¹Œ',
        'à¸¢à¸­à¸”à¸«à¸™à¸µà¹‰à¸£à¸§à¸¡ (à¸šà¸²à¸—)', '0-30 à¸§à¸±à¸™ (à¸šà¸²à¸—)',
        '31-60 à¸§à¸±à¸™ (à¸šà¸²à¸—)', '61-90 à¸§à¸±à¸™ (à¸šà¸²à¸—)', 'à¹€à¸à¸´à¸™ 90 à¸§à¸±à¸™ (à¸šà¸²à¸—)',
      ]);

      double totAll = 0, tot30 = 0, tot31_60 = 0, tot61_90 = 0, totOver = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final total = _toDouble(r['totalOutstanding']);
        final a30 = _toDouble(r['age0to30']);
        final a60 = _toDouble(r['age31to60']);
        final a90 = _toDouble(r['age61to90']);
        final aOver = _toDouble(r['ageOver90']);
        totAll += total;
        tot30 += a30;
        tot31_60 += a60;
        tot61_90 += a90;
        totOver += aOver;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['memberCode']?.toString() ?? ''),
          TextCellValue(r['customerName']?.toString() ?? ''),
          TextCellValue(r['phone']?.toString() ?? ''),
          TextCellValue(_nf.format(total)),
          TextCellValue(_nf.format(a30)),
          TextCellValue(_nf.format(a60)),
          TextCellValue(_nf.format(a90)),
          TextCellValue(_nf.format(aOver)),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', 'à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™',
        _nf.format(totAll), _nf.format(tot30),
        _nf.format(tot31_60), _nf.format(tot61_90), _nf.format(totOver),
      ]);

      return await _saveExcel(excel, 'tmp_ar_aging');
    } catch (e) {
      debugPrint('âŒ [AccountingExport] _buildArAgingReport: $e');
      return null;
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  // ══════════════════════════════════════════════════════════════════════════
  // 📋 7. รายงานสรุปภาษีหัก ณ ที่จ่าย (Withholding Tax - WHT Pack)
  //    ยื่นแบบ ภ.ง.ด.3 (บุคคล) / ภ.ง.ด.53 (นิติบุคคล)
  //    ค่าเช่า 5%, ค่าขนส่ง 1%, ค่าจ้างทำของ/บริการ 3%, ค่าโฆษณา 2%
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildWhtSummaryReportPublic(DateTime start, DateTime end) =>
      _buildWhtSummaryReport(start, end);

  Future<File?> _buildWhtSummaryReport(DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          id,
          title,
          amount,
          category,
          expenseDate,
          note,
          COALESCE(type, 'EXPENSE') as type
        FROM expense
        WHERE expenseDate BETWEEN :start AND :end
          AND (type = 'EXPENSE' OR type IS NULL)
        ORDER BY expenseDate ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['สรุปภาษีหัก ณ ที่จ่าย WHT'];
      _removeDefaultSheet(excel);

      final periodLabel = '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
      sheet.appendRow([TextCellValue('รายงานสรุปภาษีหัก ณ ที่จ่าย (ภ.ง.ด.3 / ภ.ง.ด.53) ประจำงวด $periodLabel')]);
      sheet.appendRow([TextCellValue('')]);

      _writeHeader(sheet, [
        'ลำดับ',
        'วันที่จ่ายเงิน',
        'รายการ / ชื่อผู้รับเงิน',
        'หมวดหมู่ค่าใช้จ่าย',
        'ประเภทเงินได้พึงประเมิน',
        'จำนวนเงินก่อนหัก (บาท)',
        'อัตราภาษี (%)',
        'ภาษีหัก ณ ที่จ่าย (บาท)',
        'ยอดจ่ายสุทธิ (บาท)',
        'แบบที่ใช้ยื่น',
        'หมายเหตุ',
      ]);

      double sumBase = 0, sumTax = 0, sumNet = 0;
      int idx = 1;

      for (var r in rows) {
        final amount = _toDouble(r['amount']);
        final title = (r['title']?.toString() ?? '').toLowerCase();
        final cat = (r['category']?.toString() ?? '').toLowerCase();
        final note = (r['note']?.toString() ?? '').toLowerCase();
        final combined = '$title $cat $note';

        double rate = 0.0;
        String incomeType = 'ค่าใช้จ่ายทั่วไป (ไม่หัก ณ ที่จ่าย)';
        String filingForm = '-';

        if (combined.contains('เช่า') || combined.contains('rent')) {
          rate = 5.0;
          incomeType = 'ค่าเช่าทรัพย์สิน (ม.40(5)(ก))';
          filingForm = 'ภ.ง.ด.3 / ภ.ง.ด.53';
        } else if (combined.contains('ขนส่ง') || combined.contains('ค่ารถ') || combined.contains('logistic')) {
          rate = 1.0;
          incomeType = 'ค่าจ้างขนส่ง (ม.40(8))';
          filingForm = 'ภ.ง.ด.3 / ภ.ง.ด.53';
        } else if (combined.contains('บริการ') || combined.contains('จ้าง') || combined.contains('ซ่อม') || combined.contains('ช่าง') || combined.contains('service')) {
          rate = 3.0;
          incomeType = 'ค่าจ้างทำของ / ค่าบริการ (ม.40(8))';
          filingForm = 'ภ.ง.ด.3 / ภ.ง.ด.53';
        } else if (combined.contains('โฆษณา') || combined.contains('ads')) {
          rate = 2.0;
          incomeType = 'ค่าโฆษณา (ม.40(8))';
          filingForm = 'ภ.ง.ด.53';
        } else if (combined.contains('ที่ปรึกษา') || combined.contains('บัญชี') || combined.contains('ทนาย')) {
          rate = 3.0;
          incomeType = 'วิชาชีพอิสระ (ม.40(6))';
          filingForm = 'ภ.ง.ด.3 / ภ.ง.ด.53';
        }

        final tax = (amount * rate / 100.0).roundToDouble();
        final netPaid = amount - tax;

        sumBase += amount;
        sumTax += tax;
        sumNet += netPaid;

        sheet.appendRow([
          TextCellValue('$idx'),
          TextCellValue(_fmtDate(r['expenseDate'])),
          TextCellValue(r['title']?.toString() ?? ''),
          TextCellValue(r['category']?.toString() ?? ''),
          TextCellValue(incomeType),
          TextCellValue(_nf.format(amount)),
          TextCellValue(rate > 0 ? '$rate%' : '0%'),
          TextCellValue(_nf.format(tax)),
          TextCellValue(_nf.format(netPaid)),
          TextCellValue(filingForm),
          TextCellValue(r['note']?.toString() ?? ''),
        ]);
        idx++;
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมทั้งสิ้น',
        _nf.format(sumBase), '', _nf.format(sumTax), _nf.format(sumNet), '', '',
      ]);

      return await _saveExcel(excel, 'tmp_wht_summary');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildWhtSummaryReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 8. ทะเบียนเงินเดือนและประกันสังคม (Monthly Payroll Ledger)
  //    รวมพนักงาน 7 คน + ผู้บริหาร
  //    ส่งประกันสังคมภายในวันที่ 15 และใช้ลงบัญชีค่าแรง
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildPayrollSummaryReportPublic(DateTime start, DateTime end) =>
      _buildPayrollSummaryReport(start, end);

  Future<File?> _buildPayrollSummaryReport(DateTime start, DateTime end) async {
    try {
      final rows = await _db.query('''
        SELECT
          ep.id,
          COALESCE(ep.employee_code, CONCAT('EMP-', LPAD(ep.id, 3, '0'))) AS empCode,
          COALESCE(ep.display_name, 'พนักงาน') AS empName,
          COALESCE(ep.id_card, '') AS idCard,
          COALESCE(ep.position, 'พนักงานประจำร้าน') AS position,
          COALESCE(ep.base_salary, 0) AS baseSalary,
          COALESCE(ep.daily_wage, 0) AS dailyWage,
          COALESCE(ep.is_social_security, 1) AS isSocialSecurity,
          COALESCE(pr.work_days, 0) AS workDays,
          COALESCE(pr.daily_wage_total, 0) AS dailyWageTotal,
          (COALESCE(pr.overtime_pay, 0) + COALESCE(pr.bonus, 0) + COALESCE(pr.trip_total_fee, 0)) AS additionalPay,
          pr.gross_pay AS prGrossPay,
          pr.social_security AS prSocialSecurity,
          pr.advance_deductions AS prAdvance,
          pr.net_pay AS prNetPay,
          COALESCE(pr.status, 'ESTIMATED') AS status
        FROM employee_profile ep
        LEFT JOIN payroll_record pr ON ep.id = pr.employee_id
          AND pr.period_start >= :start AND pr.period_end <= :end
        WHERE ep.is_active = 1
        ORDER BY ep.sort_order ASC, ep.id ASC
      ''', {
        'start': start.toIso8601String().split('T')[0],
        'end': end.toIso8601String().split('T')[0],
      });

      final excel = Excel.createExcel();
      final sheet = excel['ทะเบียนเงินเดือน (Payroll)'];
      _removeDefaultSheet(excel);

      final periodLabel = '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
      sheet.appendRow([TextCellValue('ทะเบียนเงินเดือนและสมทบประกันสังคม ประจำงวด $periodLabel')]);
      sheet.appendRow([TextCellValue('')]);

      _writeHeader(sheet, [
        'ลำดับ',
        'รหัสพนักงาน',
        'ชื่อ-นามสกุล',
        'เลขบัตรประชาชน 13 หลัก',
        'ตำแหน่งงาน',
        'ค่าจ้างพื้นฐาน / เงินเดือน (บาท)',
        'เบี้ยขยัน / OT / ค่าเที่ยว (บาท)',
        'เงินได้รวม (Gross Pay) (บาท)',
        'หักประกันสังคม - ส่วนลูกจ้าง (บาท)',
        'สมทบประกันสังคม - ส่วนนายจ้าง (บาท)',
        'หักเงินเบิกล่วงหน้า (บาท)',
        'เงินได้สุทธิที่จ่ายจริง (Net Pay) (บาท)',
        'สถานะการจ่าย',
      ]);

      double sumBase = 0, sumAdd = 0, sumGross = 0;
      double sumEmployeeSS = 0, sumEmployerSS = 0, sumAdv = 0, sumNet = 0;

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final base = _toDouble(r['baseSalary']);
        final dailyTotal = _toDouble(r['dailyWageTotal']);
        final effectiveBase = base > 0 ? base : (dailyTotal > 0 ? dailyTotal : _toDouble(r['dailyWage']) * 26);
        final addPay = _toDouble(r['additionalPay']);

        final gross = r['prGrossPay'] != null
            ? _toDouble(r['prGrossPay'])
            : (effectiveBase + addPay);

        final isSS = r['isSocialSecurity'] == 1 || r['isSocialSecurity'] == true;
        double employeeSS = 0.0;
        if (isSS && effectiveBase > 0) {
          if (r['prSocialSecurity'] != null && _toDouble(r['prSocialSecurity']) > 0) {
            employeeSS = _toDouble(r['prSocialSecurity']);
          } else {
            final wageBase = effectiveBase > 15000 ? 15000 : effectiveBase;
            employeeSS = (wageBase * 0.05).roundToDouble();
          }
        }
        final employerSS = employeeSS;

        final advance = _toDouble(r['prAdvance']);
        final netPay = r['prNetPay'] != null
            ? _toDouble(r['prNetPay'])
            : (gross - employeeSS - advance);

        sumBase += effectiveBase;
        sumAdd += addPay;
        sumGross += gross;
        sumEmployeeSS += employeeSS;
        sumEmployerSS += employerSS;
        sumAdv += advance;
        sumNet += netPay;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['empCode']?.toString() ?? ''),
          TextCellValue(r['empName']?.toString() ?? ''),
          TextCellValue(r['idCard']?.toString() ?? ''),
          TextCellValue(r['position']?.toString() ?? ''),
          TextCellValue(_nf.format(effectiveBase)),
          TextCellValue(_nf.format(addPay)),
          TextCellValue(_nf.format(gross)),
          TextCellValue(_nf.format(employeeSS)),
          TextCellValue(_nf.format(employerSS)),
          TextCellValue(_nf.format(advance)),
          TextCellValue(_nf.format(netPay)),
          TextCellValue(r['status']?.toString() == 'CONFIRMED' ? 'อนุมัติจ่ายแล้ว' : 'แบบร่าง / ประมาณการ'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมทั้งสิ้น (${rows.length} คน)',
        _nf.format(sumBase),
        _nf.format(sumAdd),
        _nf.format(sumGross),
        _nf.format(sumEmployeeSS),
        _nf.format(sumEmployerSS),
        _nf.format(sumAdv),
        _nf.format(sumNet),
        '',
      ]);

      return await _saveExcel(excel, 'tmp_payroll_summary');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildPayrollSummaryReport: $e');
      return null;
    }
  }

  // ðŸ› ï¸ HELPERS
  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•

  void _removeDefaultSheet(Excel excel) {
    try {
      excel.delete('Sheet1');
    } catch (_) {}
  }

  void _writeHeader(Sheet sheet, List<String> columns) {
    sheet.appendRow(columns.map((c) => TextCellValue(c)).toList());
  }

  void _writeSumRow(Sheet sheet, int _, List<String> values) {
    sheet.appendRow(values.map((v) => TextCellValue(v)).toList());
  }

  Future<File?> _saveExcel(Excel excel, String name) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/$name.xlsx';
    final bytes = excel.save();
    if (bytes == null) return null;
    final file = File(path);
    await file.writeAsBytes(bytes);
    return file;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is int) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0.0;
    if (v is num) return v.toDouble();
    return 0.0;
  }

  String _fmtDate(dynamic v) {
    if (v == null) return '';
    try {
      if (v is DateTime) return _dateFmt.format(v);
      return _dateFmt.format(DateTime.parse(v.toString()));
    } catch (_) {
      return v.toString();
    }
  }
}
