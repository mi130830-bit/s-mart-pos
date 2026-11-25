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

  Future<File?> buildExpensePlanReportPublic(DateTime start, DateTime end,
      List<Map<String, dynamic>> items) => _buildExpensePlanReport(start, end, items);

  Future<File?> _buildExpensePlanReport(DateTime start, DateTime end,
      List<Map<String, dynamic>> items) async {
    final excel = Excel.createExcel();
    final summary = excel['สรุปเงินเดือนและค่าเช่าตามแผน'];
    _writeContext(summary, start, end);
    summary.appendRow([TextCellValue('แผนรายเดือนสำหรับบัญชี ไม่ใช่รายการจ่ายจริง; หน้า 4-5 รวม 187,500 บาท ต่างจากหัวสไลด์ 184,500 บาท')]);
    _writeHeader(summary, ['ลำดับ', 'ผู้รับเงินตามแผน', 'หมวด', 'รายการ', 'ยอดต่อเดือน (บาท)']);
    final sheet = excel['แผนค่าใช้จ่ายแยกจากยอดจริง'];
    _removeDefaultSheet(excel);
    _writeContext(sheet, start, end);
    sheet.appendRow([TextCellValue('แผนจากหน้าศูนย์เอกสารในเครื่องนี้ ไม่ใช่ประวัติการจ่ายตามเดือน; ตรวจข้อมูลเริ่มต้น เลขบัตร บัญชี และวันจ่ายก่อนใช้')]);
    _writeHeader(sheet, ['ลำดับ', 'รหัสแผน', 'หมวด', 'ผู้รับเงิน', 'บทบาท',
      'เลขประจำตัวตามแผน (ยังไม่ยืนยัน)', 'ที่อยู่', 'ธนาคาร', 'เลขบัญชีตามแผน',
      'รายละเอียด', 'ยอดตามแผน', 'อัตราหักตามแผน (%)', 'ภาษีตามแผน',
      'สุทธิตามแผน', 'หมายเหตุ', 'สถานะ']);
    double total = 0;
    for (var i = 0; i < items.length; i++) {
      final r = items[i];
      final amount = _toDouble(r['grossAmount']);
      final rate = _toDouble(r['whtRate']);
      total += amount;
      if (!amount.isFinite || amount < 0 || !rate.isFinite || rate < 0 || rate > 1) {
        throw FormatException('Invalid expense plan amount');
      }
      final category = const {'RENT': 'ค่าเช่า', 'SALARY': 'เงินเดือน',
        'COMPENSATION': 'ค่าตอบแทน', 'CONSULTING': 'ค่าที่ปรึกษา'}[r['category']] ?? '${r['category'] ?? ''}';
      summary.appendRow([TextCellValue('${i + 1}'), TextCellValue('${r['payeeName'] ?? ''}'),
        TextCellValue(category), TextCellValue('${r['description'] ?? ''}'), DoubleCellValue(amount)]);
      sheet.appendRow([
        TextCellValue('${i + 1}'),
        for (final key in ['id', 'category', 'payeeName', 'payeeRole', 'payeeIdCard',
          'payeeAddress', 'bankName', 'bankAccountNo', 'description'])
          TextCellValue(r[key]?.toString() ?? ''),
        DoubleCellValue(amount),
        r['whtPending'] == true ? TextCellValue('รอคำนวณ') : DoubleCellValue(rate * 100),
        r['whtPending'] == true ? TextCellValue('รอคำนวณ') : DoubleCellValue(amount * rate),
        r['whtPending'] == true ? TextCellValue('รอคำนวณ') : DoubleCellValue(amount * (1 - rate)),
        TextCellValue(r['note']?.toString() ?? ''),
        TextCellValue('แผนเท่านั้น / ยังไม่ยืนยันการจ่าย'),
      ]);
    }
    summary.appendRow([TextCellValue('รวม'), TextCellValue(''), TextCellValue(''),
      TextCellValue('ยอดตามแผนต่อเดือน'), DoubleCellValue(total)]);
    sheet.appendRow([TextCellValue('รวมตามแผน'),
      for (var i = 1; i < 10; i++) TextCellValue(''),
      DoubleCellValue(total), TextCellValue(''), TextCellValue('รอยืนยัน'),
      TextCellValue('รอยืนยัน'), TextCellValue(''), TextCellValue('ไม่ใช่ยอดจ่ายจริง')]);
    _writePlanSchedule(excel['Payroll'], start, end,
        items.where((r) => ['SALARY', 'COMPENSATION'].contains(r['category'])).toList(), false);
    _writePlanSchedule(excel['Rent Schedule'], start, end,
        items.where((r) => r['category'] == 'RENT').toList(), true);
    return _saveExcel(excel, 'tmp_expense_plan');
  }

  void _writePlanSchedule(Sheet sheet, DateTime start, DateTime end,
      List<Map<String, dynamic>> items, bool rent) {
    _writeContext(sheet, start, end);
    sheet.appendRow([TextCellValue(rent
        ? 'เตรียมข้อมูลค่าเช่าเพื่อให้บัญชีตรวจ ภ.ง.ด.3/50 ทวิ ตามสถานะผู้จ่ายและผู้รับ; อัตราตามแผนไม่ใช่การยืนยันภาษี'
        : 'เตรียมเงินเดือน/ค่าตอบแทนสำหรับบัญชีตรวจประเภทเงินได้และ ภ.ง.ด.1; ไม่ใช้ 3% เหมารวมกับค่าตอบแทนกรรมการ')]);
    final headerRow = sheet.maxRows;
    _writeHeader(sheet, ['ลำดับ', 'ชื่อผู้รับเงิน', 'เลขผู้เสียภาษี 13 หลัก', 'ที่อยู่ผู้รับ',
      'รายการ', 'ประเภทตามแผน', 'ยอดตามแผน (บาท)', 'อัตราตามแผน (%)',
      'ภาษีตามแผน (บาท)', 'สุทธิตามแผน (บาท)', 'วันจ่ายจริง', 'หลักฐานการจ่าย',
      'เอกสารให้บัญชีตรวจ', 'ข้อมูลที่ต้องเติม/ตรวจ']);
    double gross = 0, tax = 0, net = 0;
    var pending = false;
    for (var i = 0; i < items.length; i++) {
      final r = items[i];
      final amount = _toDouble(r['grossAmount']);
      final unknown = r['whtPending'] == true || r['whtRate'] == null;
      final rate = _toDouble(r['whtRate']);
      final withheld = double.parse((amount * rate).toStringAsFixed(2));
      final netAmount = double.parse((amount - withheld).toStringAsFixed(2));
      final id = (r['payeeIdCard']?.toString() ?? '').replaceAll(RegExp(r'[\s-]'), '');
      gross += amount;
      if (unknown) { pending = true; } else { tax += withheld; net += netAmount; }
      final missing = <String>[
        'ยืนยันชื่อเต็ม/สถานะผู้รับ',
        if (!RegExp(r'^\d{13}$').hasMatch(id)) 'เลขผู้เสียภาษี 13 หลัก',
        if ((r['payeeAddress']?.toString() ?? '').trim().isEmpty) 'ที่อยู่',
        'วันจ่ายจริงและหลักฐาน',
        if (unknown) 'คำนวณภาษี',
        if (r['category'] == 'COMPENSATION') 'จำแนกประเภทค่าตอบแทน',
      ];
      sheet.appendRow([TextCellValue('${i + 1}'), TextCellValue('${r['payeeName'] ?? ''}'),
        TextCellValue(id), TextCellValue('${r['payeeAddress'] ?? ''}'),
        TextCellValue('${r['description'] ?? ''}'),
        TextCellValue(rent ? 'ค่าเช่า 40(5) ตามแผน' : r['category'] == 'SALARY' ? 'เงินเดือน 40(1) ตามแผน' : 'ค่าตอบแทน รอจำแนก'),
        DoubleCellValue(amount),
        unknown ? TextCellValue('รอคำนวณ') : DoubleCellValue(rate * 100),
        unknown ? TextCellValue('รอคำนวณ') : DoubleCellValue(withheld),
        unknown ? TextCellValue('รอคำนวณ') : DoubleCellValue(netAmount),
        TextCellValue(''), TextCellValue(''),
        TextCellValue(rent ? 'ภ.ง.ด.3 / 50 ทวิ (รอตรวจ)' : 'ภ.ง.ด.1 (รอตรวจ)'),
        TextCellValue(missing.join(', ')),
      ]);
    }
    sheet.appendRow([TextCellValue('รวม'), for (var i = 1; i < 6; i++) TextCellValue(''),
      DoubleCellValue(gross), TextCellValue(''),
      pending ? TextCellValue('ยังไม่ครบ') : DoubleCellValue(tax),
      pending ? TextCellValue('ยังไม่ครบ') : DoubleCellValue(net)]);
    for (var c = 0; c < 14; c++) {
      sheet.setColumnWidth(c, c == 0 ? 9 : c == 4 || c == 13 ? 48 : 25);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: headerRow)).cellStyle = CellStyle(
        bold: true, backgroundColorHex: ExcelColor.fromHexString('#243B63'),
        fontColorHex: ExcelColor.white, textWrapping: TextWrapping.WrapText);
    }
    sheet.setRowHeight(headerRow, 34);
    for (var r = headerRow + 1; r < sheet.maxRows; r++) {
      sheet.setRowHeight(r, 55);
      for (var c = 0; c < 14; c++) {
        final cell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
        cell.cellStyle = CellStyle(textWrapping: TextWrapping.WrapText,
          numberFormat: c >= 6 && c <= 9 ? NumFormat.standard_4 : NumFormat.standard_0,
          verticalAlign: VerticalAlign.Center,
          backgroundColorHex: c == 10 || c == 11 || c == 13 ? ExcelColor.fromHexString('#FFF2CC') : ExcelColor.white);
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 1. รายงานภาษีขาย (Sales VAT Report) — ม.87(1)
  //    เนื้อหา: บิลทุกใบที่มีการออก VAT ในช่วงเดือน
  //    คอลัมน์: วันที่, เลขที่ใบกำกับ, ชื่อลูกค้า, เลข 13 หลัก, สาขา,
  //             มูลค่าก่อนVAT, VAT 7%, ยอดรวม
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildSalesTaxReportPublic(DateTime start, DateTime end) =>
      _buildSalesTaxReport(start, end);

  Future<File?> _buildSalesTaxReport(DateTime start, DateTime end) async {
    try {
      // ดึงจาก tax_invoices (ใบกำกับเต็มรูป) + orders ทั่วไป
      final hasSnapshot = (await _db.query("SHOW TABLES LIKE 'order_audit_snapshot'")).isNotEmpty;
      final snapshotJoin = hasSnapshot
          ? 'LEFT JOIN order_audit_snapshot audit ON audit.order_id = o.id AND audit.grand_total = o.grandTotal'
          : '';
      final netSql = hasSnapshot ? 'audit.net_amount' : 'NULL';
      final vatSql = hasSnapshot ? 'audit.vat_amount' : 'NULL';
      // Same order population/date/amount as SalesRepository.getSalesStatsByDateRange.
      // VAT comes only from checkout evidence, never recomputed from today's rate.
      final rows = await _db.query('''
        SELECT o.id AS orderId, o.createdAt AS invoiceDate,
          COALESCE(ti.invoice_number, CONCAT('POS-', o.id)) AS invoiceNo,
          COALESCE(ti.customer_name, c.firstName, '') AS customerName,
          COALESCE(ti.customer_tax_id, c.taxId, '') AS customerTaxId,
          COALESCE(ti.customer_branch, '') AS customerBranch,
          $netSql AS netAmount, $vatSql AS vatAmount,
          o.grandTotal AS grandTotal,
          CASE WHEN ti.id IS NULL THEN 'บิล POS' ELSE 'บิล POS อ้างอิงใบกำกับ' END AS docType
        FROM `order` o
        LEFT JOIN customer c ON c.id = o.customerId
        LEFT JOIN tax_invoices ti ON ti.id = (
          SELECT MAX(t.id) FROM tax_invoices t
          WHERE t.order_id = o.id AND t.is_cancelled = 0
        )
        $snapshotJoin
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'UNPAID', 'PAID')
        ORDER BY o.createdAt, o.id
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      final excel = Excel.createExcel();
      final sheet = excel['ยอดขายตาม POS'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

      // Header row — สไตล์ไทยบัญชี
      _writeHeader(sheet, [
        'ลำดับ', 'วันที่บิล POS', 'เลขเอกสารอ้างอิง', 'ประเภทเอกสาร',
        'ชื่อลูกค้า / ผู้ซื้อ', 'เลขประจำตัวผู้เสียภาษี 13 หลัก',
        'สาขา', 'มูลค่าสินค้าก่อน VAT (บาท)',
        'VAT ตามเอกสารที่บันทึก (บาท)', 'มูลค่ารวมทั้งสิ้น (บาท)',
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
          TextCellValue(r['customerName']?.toString() ?? 'ลูกค้าทั่วไป'),
          TextCellValue(r['customerTaxId']?.toString() ?? ''),
          TextCellValue(r['customerBranch']?.toString() ?? ''),
          r['netAmount'] == null ? TextCellValue('รอตรวจเอกสาร') : DoubleCellValue(net),
          r['vatAmount'] == null ? TextCellValue('รอตรวจเอกสาร') : DoubleCellValue(vat),
          DoubleCellValue(total),
        ]);
      }

      // แถวผลรวม (สำนักงานบัญชีต้องการ)
      _writeSumRow(sheet, rows.length + 2,
          ['', '', '', '', '', '', 'รวมทั้งสิ้น', _nf.format(sumNet), _nf.format(sumVat), _nf.format(sumTotal)]);

      sheet.appendRow([TextCellValue('ยอดขายรวมทุกบิลตรง POS; ฐานภาษีและ VAT รวมเฉพาะรายการที่มี Snapshot ตรงกับยอดบิล ไม่ใช่ยอดยื่นภาษี')]);
      final daily = excel['สรุปขายรายวัน'];
      _writeContext(daily, start, end);
      _writeHeader(daily, ['ลำดับ', 'วันที่บิล POS', 'จำนวนบิล', 'ยอดขายรวม',
        'ฐานภาษีเฉพาะที่มีข้อมูล', 'VAT เฉพาะที่มีข้อมูล', 'บิลที่ข้อมูลภาษีไม่ครบ']);
      final groups = <String, List<double>>{};
      for (final row in rows) {
        final totals = groups.putIfAbsent(_fmtDate(row['invoiceDate']), () => [0, 0, 0, 0, 0]);
        totals[0]++;
        totals[1] += _toDouble(row['grandTotal']);
        totals[2] += _toDouble(row['netAmount']);
        totals[3] += _toDouble(row['vatAmount']);
        if (row['netAmount'] == null || row['vatAmount'] == null) totals[4]++;
      }
      var dayIndex = 0;
      for (final entry in groups.entries) {
        daily.appendRow([TextCellValue('${++dayIndex}'), TextCellValue(entry.key),
          IntCellValue(entry.value[0].toInt()), DoubleCellValue(entry.value[1]),
          DoubleCellValue(entry.value[2]), DoubleCellValue(entry.value[3]), IntCellValue(entry.value[4].toInt())]);
      }

      // ชีตรายการคืนสินค้า / ลดหนี้ฝั่งขาย (เพื่อให้บัญชีหักยอดขายและ VAT ให้ครบ)
      List<Map<String, dynamic>> returnRows = [];
      try {
        returnRows = await _db.query('''
          SELECT o.id AS orderId, o.createdAt AS returnDate,
            COALESCE(ti.invoice_number, CONCAT('POS-', o.id)) AS docNo,
            o.status AS billStatus,
            COALESCE(ti.customer_name, c.firstName, 'ลูกค้าทั่วไป') AS customerName,
            COALESCE(ti.customer_tax_id, c.taxId, '') AS customerTaxId,
            $netSql AS netAmount, $vatSql AS vatAmount,
            o.grandTotal AS grandTotal
          FROM `order` o
          LEFT JOIN customer c ON c.id = o.customerId
          LEFT JOIN tax_invoices ti ON ti.id = (
            SELECT MAX(t.id) FROM tax_invoices t
            WHERE t.order_id = o.id AND t.is_cancelled = 0
          )
          $snapshotJoin
          WHERE o.createdAt BETWEEN :start AND :end
            AND o.status NOT IN ('VOID', 'CANCELLED')
            AND EXISTS (SELECT 1 FROM orderitem oi WHERE oi.orderId = o.id AND oi.quantity < 0)
          ORDER BY o.createdAt, o.id
        ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      } catch (_) {
        returnRows = [];
      }
      final returnSheet = excel['คืนสินค้าและลดหนี้ขาย'];
      _writeContext(returnSheet, start, end);
      returnSheet.appendRow([TextCellValue('บิลที่มีการรับคืนสินค้าจากลูกค้า ใช้ตรวจประกอบการออกใบลดหนี้ (Credit Note) และหักยอดขาย/VAT')]);
      _writeHeader(returnSheet, [
        'ลำดับ', 'วันที่บิลคืน', 'เลขเอกสารอ้างอิง', 'สถานะ',
        'ชื่อลูกค้า / ผู้ซื้อ', 'เลขประจำตัวผู้เสียภาษี 13 หลัก',
        'มูลค่าก่อน VAT (บาท)', 'VAT ตามเอกสาร (บาท)', 'ยอดสุทธิบิลคืน (บาท)',
      ]);
      double retTotal = 0;
      for (int i = 0; i < returnRows.length; i++) {
        final r = returnRows[i];
        final total = _toDouble(r['grandTotal']);
        retTotal += total;
        returnSheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(r['returnDate'])),
          TextCellValue(r['docNo']?.toString() ?? ''),
          TextCellValue(r['billStatus']?.toString() ?? ''),
          TextCellValue(r['customerName']?.toString() ?? 'ลูกค้าทั่วไป'),
          TextCellValue(r['customerTaxId']?.toString() ?? ''),
          r['netAmount'] == null ? TextCellValue('รอตรวจเอกสาร') : DoubleCellValue(_toDouble(r['netAmount'])),
          r['vatAmount'] == null ? TextCellValue('รอตรวจเอกสาร') : DoubleCellValue(_toDouble(r['vatAmount'])),
          DoubleCellValue(total),
        ]);
      }
      _writeSumRow(returnSheet, returnRows.length + 3, [
        '', '', '', '', '', 'รวมยอดบิลคืน', '', '', _nf.format(retTotal),
      ]);

      return await _saveExcel(excel, 'tmp_vat_sales');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildSalesTaxReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 2. รายงานภาษีซื้อ (Purchase VAT Report) — ม.87(2)
  //    เนื้อหา: PO ทุกใบที่มีใบกำกับภาษีจากซัพพลายเออร์
  //    คอลัมน์: วันที่, เลขที่ใบกำกับผู้ขาย, ชื่อผู้ขาย, เลข 13 หลัก,
  //             เลข PO ภายใน, มูลค่าสินค้า, VAT 7%, ยอดรวม
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildPurchaseTaxReportPublic(DateTime start, DateTime end) =>
      _buildPurchaseTaxReport(start, end);

  Future<File?> _buildPurchaseTaxReport(DateTime start, DateTime end) async {
    try {
      final poColumns = await _db.query('SHOW COLUMNS FROM purchase_order');
      final supplierColumns = await _db.query('SHOW COLUMNS FROM supplier');
      final invoiceSql = poColumns.any((c) => c['Field'] == 'supplierInvoiceNo')
          ? "COALESCE(po.supplierInvoiceNo, '')" : "''";
      final branchSql = supplierColumns.any((c) => c['Field'] == 'taxBranch')
          ? "COALESCE(s.taxBranch, '')" : "''";
      final rows = await _db.query('''
        SELECT
          po.createdAt AS poDate,
          $invoiceSql AS supplierInvoiceNo,
          s.name AS supplierName,
          COALESCE(s.taxId, '') AS supplierTaxId,
          $branchSql AS supplierBranch,
          COALESCE(po.documentNo, CONCAT('PO-', LPAD(po.id, 5, '0'))) AS internalPoNo,
          NULL AS netAmount,
          NULL AS vatAmount,
          po.totalAmount AS grandTotal
        FROM purchase_order po
        LEFT JOIN supplier s ON po.supplierId = s.id
        WHERE po.createdAt BETWEEN :start AND :end
          AND po.status IN ('RECEIVED', 'COMPLETED')
        ORDER BY po.createdAt ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['ยอดซื้อรอตรวจเอกสาร'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

      _writeHeader(sheet, [
        'ลำดับ', 'วันที่สร้าง PO (ไม่ใช่วันที่ใบกำกับ)', 'เลขที่ใบกำกับภาษีผู้ขาย',
        'ชื่อผู้ขาย / ซัพพลายเออร์', 'เลขประจำตัวผู้เสียภาษี 13 หลัก',
        'สาขาผู้ขาย', 'เลขที่ PO ภายในร้าน',
        'ฐานภาษีตามเอกสาร', 'ภาษีซื้อที่ตรวจสอบแล้ว', 'ยอดตาม PO (บาท)',
        'หมายเหตุ',
      ]);

      double sumTotal = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];


        final total = _toDouble(r['grandTotal']);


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
          TextCellValue('รอตรวจเอกสาร'),
          TextCellValue('รอตรวจเอกสาร'),
          DoubleCellValue(total),
          TextCellValue(noInvoice ? 'ยังไม่มีเลขใบกำกับ: ไม่ใช่ภาษีซื้อที่ใช้สิทธิได้' : 'มีเลขอ้างอิงแล้ว แต่ยังไม่ยืนยันใบกำกับ/เดือนภาษี/สิทธิภาษีซื้อ'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 2, [
        '', '', '', '', '', '', 'รวมทั้งสิ้น',
        'ยังไม่ยืนยัน', 'ยังไม่ยืนยัน', _nf.format(sumTotal), ''
      ]);

      final expenses = await _db.query('''
        SELECT id, title, amount, category, expenseDate, note
        FROM expense
        WHERE expenseDate BETWEEN :start AND :end
          AND (type = 'EXPENSE' OR type IS NULL)
        ORDER BY expenseDate, id
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      final expenseSheet = excel['ค่าใช้จ่าย POS'];
      _writeContext(expenseSheet, start, end);
      expenseSheet.appendRow([TextCellValue('รายจ่ายตาม POS แยกจาก PO ไม่รวมยอดข้ามชีตโดยอัตโนมัติ เพื่อให้บัญชีตรวจรายการซ้ำและใบกำกับภาษี')]);
      _writeHeader(expenseSheet, ['ลำดับ', 'รหัสรายจ่าย', 'วันที่บันทึก', 'รายการ',
        'หมวด', 'ยอดตามบันทึก (บาท)', 'ฐานภาษี', 'VAT ที่ตรวจสอบแล้ว', 'หมายเหตุ']);
      double expenseTotal = 0;
      for (var i = 0; i < expenses.length; i++) {
        final row = expenses[i];
        final amount = _toDouble(row['amount']);
        expenseTotal += amount;
        expenseSheet.appendRow([TextCellValue('${i + 1}'), TextCellValue('${row['id'] ?? ''}'),
          TextCellValue(_fmtDate(row['expenseDate'])), TextCellValue('${row['title'] ?? ''}'),
          TextCellValue('${row['category'] ?? ''}'), DoubleCellValue(amount),
          TextCellValue('รอตรวจใบกำกับ'), TextCellValue('รอตรวจใบกำกับ'),
          TextCellValue('${row['note'] ?? ''}')]);
      }
      expenseSheet.appendRow([TextCellValue('รวม'), TextCellValue(''), TextCellValue(''),
        TextCellValue(''), TextCellValue(''), DoubleCellValue(expenseTotal)]);

      // ชีตเคลมและส่งคืนสินค้าให้ซัพพลายเออร์ (stock_claims)
      List<Map<String, dynamic>> claimRows = [];
      try {
        claimRows = await _db.query('''
          SELECT sc.claim_no AS claimNo, sc.created_at AS claimDate,
            COALESCE(sc.supplier_name, s.name, '') AS supplierName,
            COALESCE(s.taxId, '') AS supplierTaxId,
            sc.product_name AS productName, sc.quantity AS quantity,
            COALESCE(sc.unit, '') AS unit, sc.status AS claimStatus,
            COALESCE(sc.reason, '') AS reason
          FROM stock_claims sc
          LEFT JOIN supplier s ON s.id = sc.supplier_id
          WHERE sc.created_at BETWEEN :start AND :end
            AND sc.status != 'CANCELLED'
          ORDER BY sc.created_at, sc.id
        ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      } catch (_) {
        claimRows = [];
      }
      final claimSheet = excel['เคลมและคืนซัพพลายเออร์'];
      _writeContext(claimSheet, start, end);
      claimSheet.appendRow([TextCellValue('รายการเคลม/ส่งคืนสินค้าให้ผู้ขาย ใช้ตรวจติดตามใบลดหนี้ซื้อ (Credit Note) ก่อนหักภาษีซื้อ ภ.พ.30')]);
      _writeHeader(claimSheet, [
        'ลำดับ', 'วันที่ส่งเคลม', 'เลขที่ใบเคลม', 'ชื่อผู้ขาย / ซัพพลายเออร์',
        'เลขผู้เสียภาษีผู้ขาย', 'ชื่อสินค้า', 'จำนวน', 'หน่วย', 'สถานะเคลม', 'เหตุผล/หมายเหตุ',
      ]);
      for (var i = 0; i < claimRows.length; i++) {
        final r = claimRows[i];
        claimSheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(r['claimDate'])),
          TextCellValue('${r['claimNo'] ?? ''}'),
          TextCellValue('${r['supplierName'] ?? ''}'),
          TextCellValue('${r['supplierTaxId'] ?? ''}'),
          TextCellValue('${r['productName'] ?? ''}'),
          DoubleCellValue(_toDouble(r['quantity'])),
          TextCellValue('${r['unit'] ?? ''}'),
          TextCellValue('${r['claimStatus'] ?? ''}'),
          TextCellValue('${r['reason'] ?? ''}'),
        ]);
      }

      return await _saveExcel(excel, 'tmp_vat_purchase');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildPurchaseTaxReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 3. รายงานสินค้าและวัตถุดิบ (Stock Card / Movement) — ม.87(3)
  //    เนื้อหา: ความเคลื่อนไหวสินค้าทุกรายการในช่วงเดือน
  //    คอลัมน์: รหัส, ชื่อ, หน่วย, ยอดยกมา, รับเข้า(PO), ขายออก, ปรับปรุง, คงเหลือ
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildStockCardReportPublic(DateTime start, DateTime end) =>
      _buildStockCardReport(start, end);

  Future<File?> _buildStockCardReport(DateTime start, DateTime end) async {
    try {
      // ดึงสต็อกจริงของสินค้าที่เปิดใช้งานทุกตัว (ฐานข้อมูลเดียว)
      final rows = await _db.query('''
        SELECT
          p.id AS productId,
          p.barcode AS productCode,
          p.name AS productName,
          COALESCE(u.name, '-') AS unitName,
          GREATEST(0, COALESCE(
            p.stockQuantity - COALESCE(
              (SELECT SUM(sl_after.quantityChange)
               FROM stockledger sl_after
               WHERE sl_after.productId = p.id
                 AND sl_after.createdAt >= :start), 0
            ), 0
          )) AS openingQty,
          COALESCE(
            (SELECT SUM(sl3.quantityChange)
             FROM stockledger sl3
             WHERE sl3.productId = p.id
               AND sl3.quantityChange > 0
               AND sl3.createdAt BETWEEN :start AND :end), 0
          ) AS receivedQty,
          COALESCE(
            (SELECT ABS(SUM(sl4.quantityChange))
             FROM stockledger sl4
             WHERE sl4.productId = p.id
               AND sl4.quantityChange < 0
               AND sl4.createdAt BETWEEN :start AND :end), 0
          ) AS soldQty,
          0 AS adjustQty,
          GREATEST(0, COALESCE(p.stockQuantity, 0)) AS currentStock,
          p.costPrice AS costPerUnit
        FROM product p
        LEFT JOIN unit u ON p.unitId = u.id
        WHERE p.isActive = 1
          AND p.trackStock = 1
          AND p.deletedAt IS NULL
          AND NOT EXISTS (
            SELECT 1 FROM product_components pc
            WHERE pc.parent_product_id = p.id
          )
        ORDER BY p.name ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
      });

      final excel = Excel.createExcel();
      final sheet = excel['สรุปเคลื่อนไหวสต็อก'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

      _writeHeader(sheet, [
        'ลำดับ', 'รหัสสินค้า', 'ชื่อสินค้า', 'หน่วยนับ',
        'ยอดยกมาตามประวัติ', 'เพิ่มทุกประเภท (รวมรับคืน/ปรับเพิ่ม)',
        'ลดทุกประเภท (รวมคืนผู้ขาย/ปรับลด)', 'ปรับปรุง (รวมในเพิ่ม/ลดแล้ว)',
        'ยอดคงเหลือตามประวัติ', 'ราคาทุนปัจจุบัน/หน่วย',
        'จำนวนย้อนหลัง × ทุนปัจจุบัน (ไม่ใช่มูลค่าสิ้นงวด)',
      ]);

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final opening = _toDouble(r['openingQty']).clamp(0.0, double.infinity);
        final received = _toDouble(r['receivedQty']);
        final sold = _toDouble(r['soldQty']);
        final adjust = _toDouble(r['adjustQty']);
        final closing = (opening + received - sold + adjust).clamp(0.0, double.infinity);
        final cost = _toDouble(r['costPerUnit']);
        final totalVal = closing * cost;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['productCode']?.toString() ?? ''),
          TextCellValue(r['productName']?.toString() ?? ''),
          TextCellValue(r['unitName']?.toString() ?? '-'),
          DoubleCellValue(opening),
          DoubleCellValue(received),
          DoubleCellValue(sold),
          DoubleCellValue(adjust),
          DoubleCellValue(closing),
          DoubleCellValue(cost),
          DoubleCellValue(totalVal),
        ]);
      }

      final movements = await _db.query('''
        SELECT sl.id, sl.productId, p.barcode AS code, p.name, sl.createdAt,
          sl.transactionType, sl.quantityChange, sl.orderId, sl.note
        FROM stockledger sl JOIN product p ON p.id = sl.productId
        WHERE p.isActive = 1
          AND p.trackStock = 1
          AND p.deletedAt IS NULL
          AND NOT EXISTS (
            SELECT 1 FROM product_components pc
            WHERE pc.parent_product_id = p.id
          )
          AND sl.createdAt BETWEEN :start AND :end
        ORDER BY sl.productId, sl.createdAt, sl.id
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      final detail = excel['Stock movements'];
      _writeContext(detail, start, end);
      _writeHeader(detail, ['Ledger ID', 'Product', 'Name', 'Timestamp',
        'Type', 'Order ID', 'Note', 'Change', 'Running quantity']);
      final balances = {for (final row in rows)
        '${row['productId']}': _toDouble(row['openingQty'])};
      for (final movement in movements) {
        final key = '${movement['productId']}';
        final change = _toDouble(movement['quantityChange']);
        balances[key] = (balances[key] ?? 0) + change;
        detail.appendRow([
          TextCellValue('${movement['id']}'), TextCellValue('${movement['code']}'),
          TextCellValue('${movement['name']}'), TextCellValue('${movement['createdAt']}'),
          TextCellValue('${movement['transactionType']}'),
          TextCellValue('${movement['orderId'] ?? ''}'), TextCellValue('${movement['note'] ?? ''}'),
          DoubleCellValue(change), DoubleCellValue(balances[key]!),
        ]);
      }
      sheet.appendRow([TextCellValue('ยอดจำนวนอ้างอิงประวัติ stockledger ต้องตรวจยอดตั้งต้นและการตรวจนับ; มูลค่าคูณทุนปัจจุบัน ไม่ใช่ทุนย้อนหลัง')]);
      return await _saveExcel(excel, 'tmp_stock_card');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildStockCardReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 4. รายงานสรุปสินค้าคงเหลือสิ้นงวด (Ending Inventory)
  //    เนื้อหา: มูลค่าสต็อกรวม ณ วันสิ้นเดือน/ปี สำหรับปิดงบ
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildEndingInventoryReportPublic(DateTime asOf) =>
      _buildEndingInventoryReport(asOf);

  Future<File?> _buildEndingInventoryReport(DateTime asOf) async {
    try {
      final generatedAt = DateTime.now();
      final rows = await _db.query('''
        SELECT
          p.id, p.barcode AS code, p.name,
          COALESCE(u.name, '-') AS unitName,
          GREATEST(0, COALESCE(p.stockQuantity, 0)) AS qtyOnHand,
          p.costPrice AS costPerUnit,
          GREATEST(0, COALESCE(p.stockQuantity, 0)) * p.costPrice AS totalValue
        FROM product p
        LEFT JOIN unit u ON p.unitId = u.id
        WHERE p.isActive = 1
          AND p.trackStock = 1
          AND COALESCE(p.stockQuantity, 0) > 0
          AND p.deletedAt IS NULL
          AND NOT EXISTS (
            SELECT 1 FROM product_components pc
            WHERE pc.parent_product_id = p.id
          )
        ORDER BY p.name ASC
      ''', {});

      final excel = Excel.createExcel();
      final sheet = excel['สินค้าคงเหลือสิ้นงวด'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, asOf, asOf);

      final asOfLabel = _dateFmt.format(asOf);
      final generatedLabel = DateFormat('dd/MM/yyyy HH:mm:ss').format(generatedAt);
      sheet.appendRow([TextCellValue(
        'มูลค่าสินค้าคงเหลือตามฐานข้อมูล (สร้างรายงาน $generatedLabel / วันสิ้นงวดที่เลือก $asOfLabel)',
      )]);
      sheet.appendRow([TextCellValue(
        'ข้อมูลนี้คือยอดปัจจุบัน ณ เวลาสร้างรายงาน ไม่ใช่ยอดย้อนหลัง ณ วันสิ้นงวดที่เลือก',
      )]);
      _writeHeader(sheet, [
        'ลำดับ', 'รหัสสินค้า', 'ชื่อสินค้า', 'หน่วยนับ',
        'จำนวนคงเหลือจริง', 'ราคาทุนต่อหน่วย (บาท)',
        'มูลค่าสต็อกรวม (บาท)', 'วิธีตีราคา',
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
          DoubleCellValue(qty),
          DoubleCellValue(cost),
          DoubleCellValue(val),
          TextCellValue('ราคาทุนในทะเบียนสินค้า ณ เวลาสร้างรายงาน'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4,
          ['', '', '', '', '', 'มูลค่ารวมทั้งสิ้น', _nf.format(grandTotal), '']);

      return await _saveExcel(excel, 'tmp_ending_inventory');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildEndingInventoryReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 5. รายงานกระทบยอดรายรับแยกช่องทางชำระ (Payment Reconciliation)
  //    เนื้อหา: ยอดขายรายวัน แยก Cash / QR-Transfer / Credit / Cheque
  //    สำนักงานบัญชีใช้กระทบยอดกับ Bank Statement กสิกรไทย
  // ══════════════════════════════════════════════════════════════════════════
  Future<File?> buildSalesPaymentReconReportPublic(DateTime start, DateTime end) =>
      _buildSalesPaymentReconReport(start, end);

  Future<File?> _buildSalesPaymentReconReport(DateTime start, DateTime end) async {
    try {
      final orders = await PaymentTotalsService(_db).byOrder(start, end, strictLegacy: true);
      final debt = await _db.query('''
        SELECT id, createdAt, orderId, -amount AS receivedAmount
        FROM debtor_transaction
        WHERE createdAt BETWEEN :start AND :end
          AND transactionType IN ('DEBT_PAYMENT', 'PAYMENT')
          AND COALESCE(isDeleted, 0) = 0
        ORDER BY createdAt, id
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      final excel = Excel.createExcel();
      final sheet = excel['รับเงินตาม POS'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);
      sheet.appendRow([TextCellValue('ใช้การจัดสรรรับเงินเดียวกับหน้าการเงิน POS หักเงินทอนแล้ว; เงินเชื่อไม่ใช่เงินรับ')]);
      _writeHeader(sheet, ['ประเภท', 'เลขอ้างอิง', 'ยอดบิล', 'เงินสดสุทธิ',
        'โอน/บัตรตาม POS', 'เงินเชื่อ', 'รับชำระหนี้', 'รับเงินจริงรวม']);
      double sales = 0, cash = 0, transfer = 0, credit = 0, debtTotal = 0;
      for (final order in orders) {
        final amounts = order['totals'] as Map<String, double>;
        if ((amounts['UNKNOWN'] ?? 0).abs() > 0.001) {
          throw StateError('บิล #${order['id']} ไม่ระบุวิธีรับเงิน ตรวจยอดรับเงินจริงก่อน');
        }
        final c = amounts['CASH'] ?? 0;
        final t = amounts['TRANSFER'] ?? 0;
        final cr = amounts['CREDIT'] ?? 0;
        final total = _toDouble(order['grandTotal']);
        sales += total; cash += c; transfer += t; credit += cr;
        sheet.appendRow([TextCellValue('บิล POS'), TextCellValue('${order['id']}'),
          DoubleCellValue(total), DoubleCellValue(c), DoubleCellValue(t),
          DoubleCellValue(cr), DoubleCellValue(0), DoubleCellValue(c + t)]);
      }
      for (final row in debt) {
        final amount = _toDouble(row['receivedAmount']);
        debtTotal += amount;
        sheet.appendRow([TextCellValue('รับชำระหนี้ ${_fmtDate(row['createdAt'])}'),
          TextCellValue('DT-${row['id']} / POS-${row['orderId'] ?? '-'}'),
          DoubleCellValue(0), DoubleCellValue(0), DoubleCellValue(0),
          DoubleCellValue(0), DoubleCellValue(amount), DoubleCellValue(amount)]);
      }
      sheet.appendRow([TextCellValue('รวมตรงกับหน้าการเงิน POS'), TextCellValue(''),
        DoubleCellValue(sales), DoubleCellValue(cash), DoubleCellValue(transfer),
        DoubleCellValue(credit), DoubleCellValue(debtTotal), DoubleCellValue(cash + transfer + debtTotal)]);
      return await _saveExcel(excel, 'tmp_sales_recon');
    } catch (e) {
      lastError = 'ตรวจยอดรับเงินไม่สำเร็จ: $e';
      debugPrint('[AccountingExport] receipts: $e');
      return null;
    }
  }
  Future<File?> buildArAgingReportPublic(DateTime asOf) =>
      _buildArAgingReport(asOf);

  Future<File?> _buildArAgingReport(DateTime asOf) async {
    try {
      final generatedAt = DateTime.now();
      final asOfCutoff = DateTime(asOf.year, asOf.month, asOf.day, 23, 59, 59);
      final rows = await _db.query('''
        SELECT
          c.id AS customerId,
          c.firstName AS customerName,
          c.phone,
          c.memberCode,
          c.currentDebt AS totalOutstanding,
          COALESCE(SUM(o.grandTotal - COALESCE(o.received, 0)), 0) AS billOutstanding,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 0 AND 30
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age0to30,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 31 AND 60
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age31to60,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) BETWEEN 61 AND 90
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS age61to90,
          SUM(CASE WHEN DATEDIFF(:asOf, DATE(o.createdAt)) > 90
              THEN o.grandTotal - COALESCE(o.received, 0) ELSE 0 END) AS ageOver90
        FROM customer c
        LEFT JOIN `order` o ON o.customerId = c.id AND o.status = 'UNPAID'
          AND (o.grandTotal - COALESCE(o.received, 0)) > 0
          AND o.createdAt <= :asOf
        WHERE c.currentDebt > 0.01
        GROUP BY c.id, c.firstName, c.phone, c.memberCode, c.currentDebt
        HAVING totalOutstanding > 0
        ORDER BY totalOutstanding DESC
      ''', {'asOf': asOfCutoff.toIso8601String()});

      final excel = Excel.createExcel();
      final sheet = excel['ลูกหนี้คงค้าง (AR Aging)'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, asOf, asOf);

      final asOfLabel = _dateFmt.format(asOf);
      sheet.appendRow([TextCellValue('ลูกหนี้ปัจจุบัน ณ ${_fmtDate(generatedAt)} / วันสิ้นงวดที่เลือก $asOfLabel')]);
      sheet.appendRow([TextCellValue('ยอดและอายุหนี้ ณ เวลาสร้าง ไม่ใช่ยอดย้อนหลังหรือวันครบกำหนดชำระ')]);

      _writeHeader(sheet, [
        'ลำดับ', 'รหัสสมาชิก', 'ชื่อลูกค้า / ผู้รับเหมา', 'โทรศัพท์',
        'ยอดหนี้รวม (บาท)', '0-30 วัน (บาท)',
        '31-60 วัน (บาท)', '61-90 วัน (บาท)', 'เกิน 90 วัน (บาท)', 'ส่วนต่างกับหนี้ POS (ยังจัดอายุไม่ได้)',
      ]);

      double totAll = 0, tot30 = 0, tot31_60 = 0, tot61_90 = 0, totOver = 0, totUnallocated = 0;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final total = _toDouble(r['totalOutstanding']);
        final a30 = _toDouble(r['age0to30']);
        final a60 = _toDouble(r['age31to60']);
        final a90 = _toDouble(r['age61to90']);
        final aOver = _toDouble(r['ageOver90']);
        final unallocated = total - _toDouble(r['billOutstanding']);
        totUnallocated += unallocated;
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
          DoubleCellValue(total),
          DoubleCellValue(a30),
          DoubleCellValue(a60),
          DoubleCellValue(a90),
          DoubleCellValue(aOver),
          DoubleCellValue(unallocated),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', 'รวมทั้งสิ้น',
        _nf.format(totAll), _nf.format(tot30),
        _nf.format(tot31_60), _nf.format(tot61_90), _nf.format(totOver), _nf.format(totUnallocated),
      ]);

      return await _saveExcel(excel, 'tmp_ar_aging');
    } catch (e) {
      debugPrint('❌ [AccountingExport] _buildArAgingReport: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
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
      _writeContext(sheet, start, end);

      final periodLabel = '${_dateFmt.format(start)} - ${_dateFmt.format(end)}';
      sheet.appendRow([TextCellValue('รายการรายจ่ายรอตรวจภาษีหัก ณ ที่จ่าย ประจำงวด $periodLabel')]);
      sheet.appendRow([TextCellValue('ยังไม่มีทะเบียนหักภาษีที่ยืนยันแล้ว ไม่ใช่แบบ ภ.ง.ด. หรือหนังสือรับรอง 50 ทวิ')]);

      _writeHeader(sheet, [
        'ลำดับ',
        'วันที่บันทึกรายจ่าย (ต้องตรวจวันจ่ายจริง)',
        'รายการ (ต้องยืนยันผู้รับเงิน)',
        'หมวดหมู่ค่าใช้จ่าย',
        'ประเภทเงินได้พึงประเมิน',
        'จำนวนเงินตามบันทึก (ต้องยืนยันฐานภาษี)',
        'อัตราภาษี (%)',
        'ภาษีหัก ณ ที่จ่าย (บาท)',
        'ยอดจ่ายสุทธิ (บาท)',
        'แบบที่ใช้ยื่น',
        'หมายเหตุ',
      ]);

      double sumBase = 0;
      int idx = 1;

      for (var r in rows) {
        final amount = _toDouble(r['amount']);
        sumBase += amount;

        sheet.appendRow([
          TextCellValue('$idx'),
          TextCellValue(_fmtDate(r['expenseDate'])),
          TextCellValue(r['title']?.toString() ?? ''),
          TextCellValue(r['category']?.toString() ?? ''),
          TextCellValue('รอจำแนกประเภทเงินได้'),
          DoubleCellValue(amount),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('ยังไม่ยืนยัน'),
          TextCellValue('รอตรวจผู้จ่าย/ผู้รับ/ประเภทเงินได้'),
          TextCellValue(r['note']?.toString() ?? ''),
        ]);
        idx++;
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมทั้งสิ้น',
        _nf.format(sumBase), '', 'ยังไม่ยืนยัน', 'ยังไม่ยืนยัน', '', '',
      ]);

      // ✅ ดึงข้อมูลทะเบียนหัก ณ ที่จ่าย (wht_records) ที่ยืนยันแล้วมาใส่เพิ่มอีกชีต
      try {
        final whtRows = await _db.query('''
          SELECT doc_no, form_type, payment_date, payee_name, payee_tax_id,
                 income_description, gross_amount, wht_rate, wht_amount, payer_condition
          FROM wht_records
          WHERE payment_date BETWEEN :start AND :end
          ORDER BY payment_date ASC, id ASC
        ''', {
          'start': DateFormat('yyyy-MM-dd').format(start),
          'end': DateFormat('yyyy-MM-dd').format(end),
        });
        if (whtRows.isNotEmpty) {
          final whtSheet = excel['ทะเบียน 50 ทวิ (ยืนยันแล้ว)'];
          _writeContext(whtSheet, start, end);
          whtSheet.appendRow([TextCellValue('ทะเบียนหักภาษี ณ ที่จ่าย (ยืนยันแล้ว) ประจำงวด $periodLabel')]);
          _writeHeader(whtSheet, [
            'เลขที่ 50 ทวิ',
            'แบบที่ยื่น',
            'วันที่จ่าย',
            'ผู้ถูกหักภาษี',
            'เลข 13 หลัก',
            'ประเภทเงินได้',
            'ยอดเงินได้ (บาท)',
            'อัตรา (%)',
            'ภาษีที่หัก (บาท)',
            'เงื่อนไข',
          ]);
          double sumGross = 0;
          double sumTax = 0;
          for (final w in whtRows) {
            final gross = _toDouble(w['gross_amount']);
            final rate = _toDouble(w['wht_rate']);
            final tax = _toDouble(w['wht_amount']);
            sumGross += gross;
            sumTax += tax;
            whtSheet.appendRow([
              TextCellValue(w['doc_no']?.toString() ?? ''),
              TextCellValue(w['form_type']?.toString() ?? ''),
              TextCellValue(_fmtDate(w['payment_date'])),
              TextCellValue(w['payee_name']?.toString() ?? ''),
              TextCellValue(w['payee_tax_id']?.toString() ?? ''),
              TextCellValue(w['income_description']?.toString() ?? ''),
              DoubleCellValue(gross),
              DoubleCellValue(rate * 100),
              DoubleCellValue(tax),
              TextCellValue(w['payer_condition']?.toString() ?? ''),
            ]);
          }
          _writeSumRow(whtSheet, whtRows.length + 3, [
            '', '', '', '', '', 'รวมทั้งสิ้น',
            _nf.format(sumGross), '', _nf.format(sumTax), '',
          ]);
        }
      } catch (e) {
        debugPrint('ℹ️ [AccountingExport] wht_records optional skip: $e');
      }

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
          pr.baseSalary,
          COALESCE(ep.daily_wage, 0) AS dailyWage,
          COALESCE(ep.is_social_security, 1) AS isSocialSecurity,
          COALESCE(pr.workDays, 0) AS workDays,
          COALESCE(pr.dailyWageTotal, 0) AS dailyWageTotal,
          COALESCE(pr.additionalPay, 0) AS additionalPay,
          pr.prGrossPay,
          pr.prSocialSecurity,
          pr.prAdvance,
          pr.prNetPay,
          COALESCE(pr.status, 'ESTIMATED') AS status
        FROM employee_profile ep
        LEFT JOIN (
          SELECT
            employee_id,
            SUM(COALESCE(base_salary, 0)) AS baseSalary,
            SUM(COALESCE(work_days, 0)) AS workDays,
            SUM(COALESCE(daily_wage_total, 0)) AS dailyWageTotal,
            SUM(COALESCE(overtime_pay, 0) + COALESCE(bonus, 0) + COALESCE(trip_total_fee, 0)) AS additionalPay,
            SUM(gross_pay) AS prGrossPay,
            SUM(social_security) AS prSocialSecurity,
            SUM(advance_deductions) AS prAdvance,
            SUM(net_pay) AS prNetPay,
            MAX(status) AS status
          FROM payroll_record
          WHERE period_end >= :start AND period_end <= :end
          GROUP BY employee_id
        ) pr ON ep.id = pr.employee_id
        WHERE ep.is_active = 1 OR pr.employee_id IS NOT NULL
        ORDER BY ep.sort_order ASC, ep.id ASC
      ''', {
        'start': start.toIso8601String().split('T')[0],
        'end': end.toIso8601String().split('T')[0],
      });

      final excel = Excel.createExcel();
      final sheet = excel['ทะเบียนเงินเดือน (Payroll)'];
      _removeDefaultSheet(excel);
      _writeContext(sheet, start, end);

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
      double sumEmployeeSS = 0, sumAdv = 0, sumNet = 0;

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final base = _toDouble(r['baseSalary']);
        final dailyTotal = _toDouble(r['dailyWageTotal']);
        final hasPayroll = r['prGrossPay'] != null;
        final effectiveBase = hasPayroll ? (base > 0 ? base : dailyTotal) : 0.0;
        final addPay = _toDouble(r['additionalPay']);

        final gross = _toDouble(r['prGrossPay']);
        // Preserve recorded zero; never fabricate payroll or contributions.
        final employeeSS = _toDouble(r['prSocialSecurity']);

        final advance = _toDouble(r['prAdvance']);
        final netPay = _toDouble(r['prNetPay']);

        sumBase += effectiveBase;
        sumAdd += addPay;
        sumGross += gross;
        sumEmployeeSS += employeeSS;
        sumAdv += advance;
        sumNet += netPay;

        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(r['empCode']?.toString() ?? ''),
          TextCellValue(r['empName']?.toString() ?? ''),
          TextCellValue(r['idCard']?.toString() ?? ''),
          TextCellValue(r['position']?.toString() ?? ''),
          hasPayroll ? DoubleCellValue(effectiveBase) : TextCellValue('ยังไม่มีงวดเงินเดือน'),
          hasPayroll ? DoubleCellValue(addPay) : TextCellValue(''),
          hasPayroll ? DoubleCellValue(gross) : TextCellValue(''),
          r['prSocialSecurity'] == null ? TextCellValue('ยังไม่ยืนยัน') : DoubleCellValue(employeeSS),
          TextCellValue('รอตรวจยอดนำส่งนายจ้าง'),
          r['prAdvance'] == null ? TextCellValue('') : DoubleCellValue(advance),
          r['prNetPay'] == null ? TextCellValue('ยังไม่ยืนยัน') : DoubleCellValue(netPay),
          TextCellValue(r['status']?.toString() ?? 'ยังไม่มีงวดเงินเดือน'),
        ]);
      }

      _writeSumRow(sheet, rows.length + 4, [
        '', '', '', '', 'รวมเฉพาะค่าที่บันทึก (${rows.length} รายการ)',
        _nf.format(sumBase),
        _nf.format(sumAdd),
        _nf.format(sumGross),
        _nf.format(sumEmployeeSS),
        'ยังไม่ยืนยัน',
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

  // 🛠️ HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void _removeDefaultSheet(Excel excel) {
    try {
      excel.delete('Sheet1');
    } catch (_) {}
  }

  void _writeHeader(Sheet sheet, List<String> columns) {
    sheet.appendRow(columns.map((c) => TextCellValue(c)).toList());
  }

  void _writeContext(Sheet sheet, DateTime start, DateTime end) {
    final settings = SettingsService();
    sheet.appendRow([TextCellValue('เตรียมบัญชีบริษัทจด VAT — ตรวจเอกสารและข้อมูลบริษัทก่อนยื่น')]);
    sheet.appendRow([TextCellValue('บริษัท: ${_company['name']?.isNotEmpty == true ? _company['name'] : 'รอจดทะเบียน/ระบุชื่อ'}'),
      TextCellValue('เลขผู้เสียภาษีบริษัท: ${_company['taxId'] ?? ''}')]);
    sheet.appendRow([TextCellValue('ที่อยู่บริษัท: ${_company['address'] ?? ''}'),
      TextCellValue('สาขา: ${_company['branch'] ?? ''}')]);
    sheet.appendRow([TextCellValue('ช่วงที่เลือก ${_fmtDate(start)} - ${_fmtDate(end)}'),
      TextCellValue('สร้าง ${DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.now())}')]);
    sheet.appendRow([TextCellValue('เริ่มบริษัท: ${_company['companyStart'] ?? 'ยังไม่ระบุ'} / เริ่ม VAT: ${_company['vatStart'] ?? 'ยังไม่ระบุ'} / ร้านต้นทาง POS: ${settings.shopName}')]);
  }

  void _writeSumRow(Sheet sheet, int _, List<String> values) {
    sheet.appendRow(values.map<CellValue>((v) {
      final number = double.tryParse(v.replaceAll(',', ''));
      return number == null ? TextCellValue(v) : DoubleCellValue(number);
    }).toList());
  }

  Future<File?> _saveExcel(Excel excel, String name) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/${name}_${const Uuid().v4()}.xlsx';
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
    if (v is String) {
      final parsed = double.tryParse(v);
      if (parsed != null && parsed.isFinite) return parsed;
      throw FormatException('Invalid recorded number');
    }
    if (v is num) return v.toDouble();
    throw FormatException('Invalid recorded number');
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
