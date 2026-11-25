import 'dart:io';
import 'dart:convert';
import 'package:archive/archive_io.dart';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../services/mysql_service.dart';
import 'settings_service.dart';
import 'sales/payment_totals_service.dart';
import 'pdf/accounting_pack_pdf.dart';
part 'accounting_export_tax_books_part.dart';
part 'accounting_export_inventory_ar_part.dart';
part 'accounting_export_wht_payroll_part.dart';

/// Eight POS-sourced preparation workbooks. Missing tax evidence stays explicit.
/// These drafts do not replace statutory filings or verified source documents.
class AccountingExportService {
  final MySQLService _db;

  AccountingExportService({MySQLService? db, Map<String, String> companyProfile = const {}})
      : _db = db ?? MySQLService(), _company = Map.unmodifiable(companyProfile);
  final Map<String, String> _company;

  final _nf = NumberFormat('#,##0.00');
  final _dateFmt = DateFormat('dd/MM/yyyy');
  final _fileDateFmt = DateFormat('yyyy-MM');
  String? lastError;
  String? lastPreviewPath;

  // ══════════════════════════════════════════════════════════════════════════
  // 🎯 MASTER METHOD: สร้าง ZIP บรรจุ Excel ทุกหมวดในครั้งเดียว
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> exportMonthlyAccountingPack(
      DateTime start, DateTime end, {
        bool includePreview = false,
        List<Map<String, dynamic>> expensePlan = const [],
        List<File> bankStatements = const [],
      }) async {
    lastError = null;
    lastPreviewPath = null;
    List<File?> results = [];
    File? partialZip;
    ZipFileEncoder? encoder;
    File? preview;
    bool completed = false;
    try {
      for (final entry in {'companyStart': 'บริษัท', 'vatStart': 'VAT'}.entries) {
        final effective = DateTime.tryParse(_company[entry.key] ?? '');
        if (effective != null && start.isBefore(effective)) {
          lastError = 'ช่วงที่เลือกเริ่มก่อนวันเริ่ม${entry.value} ${_fmtDate(effective)} กรุณาเลือกช่วงวันที่ใหม่เพื่อไม่รวมยอดร้านเดิม';
          return null;
        }
      }
      final statementBytes = <String, List<int>>{};
      for (var i = 0; i < bankStatements.length; i++) {
        final file = bankStatements[i];
        final name = file.uri.pathSegments.last;
        final extension = name.split('.').last.toLowerCase();
        if (!['xlsx', 'xls', 'csv'].contains(extension)) {
          throw FormatException('Statement ต้องเป็น Excel หรือ CSV');
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) throw FormatException('Statement ว่าง: $name');
        statementBytes['Bank_Statements/${i + 1}_${name.replaceAll(RegExp(r'[^a-zA-Z0-9ก-๙._ -]'), '_')}'] = bytes;
      }
      if (!_db.isConnected()) await _db.connect();
      final label = _fileDateFmt.format(start);

      // สร้างไฟล์ Excel ทุกรายการแบบ Parallel สูงสุด
      results = await Future.wait([
        _buildSalesTaxReport(start, end),       // 01_VAT_Sales
        _buildPurchaseTaxReport(start, end),    // 02_VAT_Purchase
        _buildStockCardReport(start, end),      // 03_Stock_Card_Sec87
        _buildEndingInventoryReport(end),       // 04_Ending_Inventory
        _buildSalesPaymentReconReport(start, end), // 05_Sales_Recon
        _buildArAgingReport(end),              // 06_AR_Aging
        _buildWhtSummaryReport(start, end),
        _buildPayrollSummaryReport(start, end),
      ]);

      final filenames = [
        '01_VAT_Sales_Tax_Report_$label.xlsx',
        '02_VAT_Purchase_Tax_Report_$label.xlsx',
        '03_Stock_Card_Movement_Sec87_$label.xlsx',
        '04_Ending_Inventory_Valuation_$label.xlsx',
        '05_Sales_Payment_Recon_$label.xlsx',
        '06_AR_Aging_Report_$label.xlsx',
        '07_WHT_Review_$label.xlsx',
        '08_Payroll_Review_$label.xlsx',
      ];

      final missing = <String>[
        for (var i = 0; i < results.length; i++)
          if (results[i] == null) filenames[i],
      ];
      if (missing.isNotEmpty) {
        lastError = 'สร้างชุดเอกสารไม่ครบ: ${missing.join(', ')}';
        return null;
      }

      if (includePreview) {
        final plan = await _buildExpensePlanReport(start, end, expensePlan);
        results.add(plan);
        filenames.add('09_Expense_Plan_$label.xlsx');
        if (plan == null) {
          lastError = 'สร้างรายละเอียดแผนค่าใช้จ่ายไม่สำเร็จ';
          return null;
        }
      }

      // บีบอัดเป็น ZIP เดียว
      final dir = await getApplicationDocumentsDirectory();
      final zipPath =
          '${dir.path}/Accounting_${DateFormat('yyyyMMdd').format(start)}_${DateFormat('yyyyMMdd').format(end)}_${const Uuid().v4()}.zip';
      if (includePreview) {
        final books = <Excel>[];
        for (final file in results) {
          books.add(Excel.decodeBytes(await file!.readAsBytes()));
        }
        final bytes = await AccountingPackPdf().generate(books, start: start, end: end);
        preview = File(zipPath.replaceAll('.zip', '.pdf'));
        await preview.writeAsBytes(bytes, flush: true);
      }
      partialZip = File('$zipPath.partial');
      encoder = ZipFileEncoder();
      encoder.create(partialZip.path);

      for (int i = 0; i < results.length; i++) {
        if (results[i] != null) {
          encoder.addFile(results[i]!, filenames[i]);
        }
      }
      if (preview != null) encoder.addFile(preview, '00_Accounting_Review.pdf');
      for (final entry in statementBytes.entries) {
        encoder.addArchiveFile(ArchiveFile(entry.key, entry.value.length, entry.value));
      }
      if (includePreview || statementBytes.isNotEmpty) {
        final manifest = utf8.encode([
          'ชุดข้อมูลสำนักงานบัญชี ${_fmtDate(start)} - ${_fmtDate(end)}',
          'โหมดเตรียมบริษัทจด VAT: ${_company['name'] ?? 'ยังไม่ระบุชื่อบริษัท'}',
          'ข้อมูลรายการมาจากฐาน POS ที่เชื่อมอยู่ ตรวจว่าเป็นฐานบริษัทใหม่ก่อนใช้จริง ชุดนี้ไม่ย้าย/แปลงประวัติร้านเดิมเป็นรายการบริษัท',
          'เลขผู้เสียภาษี ${_company['taxId'] ?? ''} / สาขา ${_company['branch'] ?? ''}',
          'วันเริ่มบริษัท ${_company['companyStart'] ?? 'ยังไม่ระบุ'} / เริ่ม VAT ${_company['vatStart'] ?? 'ยังไม่ระบุ'}',
          '09_Expense_Plan: Payroll และ Rent Schedule เป็นแผน ยังไม่ยืนยันการจ่ายจริง',
          '08_Payroll_Review: งวดเงินเดือนที่บันทึกจริง แยกจากแผน อย่านับรวมซ้ำ',
          '01_VAT_Sales: ยอดขายและ VAT ตามหลักฐานที่บันทึก ไม่ประมาณ VAT ของบิลที่ขาดข้อมูล',
          '02_VAT_Purchase: ยอดซื้อ PO และค่าใช้จ่าย POS แยกชีต ต้องตรวจใบกำกับ/เดือนภาษีก่อนใช้สิทธิ',
          'Bank Statement: ${statementBytes.isEmpty ? 'ยังไม่ได้แนบ ต้องดาวน์โหลดจากธนาคาร' : 'แนบ ${statementBytes.length} ไฟล์ต้นฉบับ'}',
          ...statementBytes.keys,
          'Statement เป็นไฟล์ต้นฉบับ ยังไม่ตรวจรูปแบบ เนื้อหา บัญชีธนาคาร หรือความครอบคลุมช่วงวันที่',
          'ใช้ 05_Sales_Payment_Recon ประกอบการกระทบยอดกับ Statement ไม่มีการจับคู่ธุรกรรมอัตโนมัติ',
          'ช่องรอคำนวณ/ยังไม่ยืนยัน/ข้อมูลไม่ครบไม่ใช่ยอดศูนย์ และไม่ใช่ไฟล์นำเข้า e-Filing',
        ].join('\r\n'));
        encoder.addArchiveFile(ArchiveFile('00_README.txt', manifest.length, manifest));
      }
      encoder.close();
      encoder = null;
      final zip = await partialZip.rename(zipPath);
      lastPreviewPath = preview?.path;
      completed = true;
      return zip;
    } catch (e, st) {
      lastError = 'สร้างชุดเอกสารไม่สำเร็จ กรุณาตรวจสอบฐานข้อมูลและพื้นที่จัดเก็บ';
      debugPrint('❌ [AccountingExport] exportMonthlyAccountingPack: $e\n$st');
      return null;
    } finally {
      try { encoder?.close(); } catch (_) {}
      if (partialZip != null) {
        try { if (await partialZip.exists()) await partialZip.delete(); } catch (_) {}
      }
      for (final file in results) {
        try { if (file != null) await file.delete(); } catch (_) {}
      }
      if (!completed && preview != null) {
        try { if (await preview.exists()) await preview.delete(); } catch (_) {}
      }
    }
  }

  Future<File?> buildExpensePlanReportPublic(
          DateTime start, DateTime end, List<Map<String, dynamic>> items) =>
      _buildExpensePlanReport(start, end, items);

  Future<File?> buildSalesTaxReportPublic(DateTime start, DateTime end) =>
      _buildSalesTaxReport(start, end);

  Future<File?> buildPurchaseTaxReportPublic(DateTime start, DateTime end) =>
      _buildPurchaseTaxReport(start, end);

  Future<File?> buildStockCardReportPublic(DateTime start, DateTime end) =>
      _buildStockCardReport(start, end);

  Future<File?> buildEndingInventoryReportPublic(DateTime asOf) =>
      _buildEndingInventoryReport(asOf);

  Future<File?> buildSalesPaymentReconReportPublic(
          DateTime start, DateTime end) =>
      _buildSalesPaymentReconReport(start, end);

  Future<File?> buildArAgingReportPublic(DateTime asOf) =>
      _buildArAgingReport(asOf);

  Future<File?> buildWhtSummaryReportPublic(DateTime start, DateTime end) =>
      _buildWhtSummaryReport(start, end);

  Future<File?> buildPayrollSummaryReportPublic(DateTime start, DateTime end) =>
      _buildPayrollSummaryReport(start, end);
}
