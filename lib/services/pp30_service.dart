import 'dart:io';
import 'dart:math' as math;
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/pp30_summary.dart';
import 'mysql_service.dart';
import 'settings_service.dart';

class Pp30Calculator {
  const Pp30Calculator._();

  static double round2(double v) => (v * 100).roundToDouble() / 100;

  /// Pure computation engine for PP.30 (ประมวลรัษฎากร ม.82/3 - ม.87).
  static Pp30Summary compute({
    required int year,
    required int month,
    required List<Map<String, dynamic>> orderRows,
    required List<Map<String, dynamic>> poRows,
    required List<Map<String, dynamic>> expenseRows,
    required Pp30MonthlyLedgerEntry ledger,
    int pendingTaxInvoiceCount = 0,
    int cancelledTaxInvoiceCount = 0,
    int openClaimsCount = 0,
  }) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0, 23, 59, 59);
    final nextMonth = month == 12 ? 1 : month + 1;
    final nextYear = month == 12 ? year + 1 : year;
    final paperDeadline = DateTime(nextYear, nextMonth, 15);
    final eFilingDeadline = DateTime(nextYear, nextMonth, 23);

    double outputSalesBase = 0.0;
    double outputVat = 0.0;
    double salesReturnBase = 0.0;
    double salesReturnVat = 0.0;
    int verifiedSalesCount = 0;
    int unverifiedSalesCount = 0;
    double unverifiedSalesGross = 0.0;

    final outputItems = <Pp30VatLineItem>[];
    final inputItems = <Pp30VatLineItem>[];
    final excludedItems = <Pp30VatLineItem>[];

    for (final r in orderRows) {
      final orderId = _asInt(r['orderId']);
      final grand = round2(_asDouble(r['grandTotal']));
      final docDate = _parseDate(r['invoiceDate']) ?? start;
      final docNo = r['invoiceNo']?.toString() ?? 'POS-$orderId';
      final party = r['customerName']?.toString() ?? 'ลูกค้าทั่วไป';
      final taxId = r['customerTaxId']?.toString() ?? '';
      final hasNet = r['netAmount'] != null;
      final hasVat = r['vatAmount'] != null;

      if (!hasNet || !hasVat) {
        unverifiedSalesCount++;
        unverifiedSalesGross = round2(unverifiedSalesGross + grand);
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'ORDER',
          sourceId: orderId,
          docDate: docDate,
          docNo: docNo,
          refNo: 'POS-$orderId',
          partyName: party,
          partyTaxId: taxId,
          taxableBase: 0,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: 'ขาดหลักฐาน Snapshot/ใบกำกับเต็มรูป (ยังไม่รวมใน ภ.พ.30)',
          eligible: false,
        ));
        continue;
      }

      final net = round2(_asDouble(r['netAmount']));
      final vat = round2(_asDouble(r['vatAmount']));
      verifiedSalesCount++;

      if (grand < 0 || vat < 0) {
        salesReturnBase = round2(salesReturnBase + net.abs());
        salesReturnVat = round2(salesReturnVat + vat.abs());
        outputItems.add(Pp30VatLineItem(
          sourceType: 'RETURN',
          sourceId: orderId,
          docDate: docDate,
          docNo: docNo,
          refNo: 'POS-$orderId',
          partyName: party,
          partyTaxId: taxId,
          taxableBase: net,
          vatAmount: vat,
          grandTotal: grand,
          statusNote: 'คืนสินค้า/ลดหนี้ขาย (หักภาษีขาย)',
          eligible: true,
        ));
      } else {
        outputSalesBase = round2(outputSalesBase + net);
        outputVat = round2(outputVat + vat);
        outputItems.add(Pp30VatLineItem(
          sourceType: 'ORDER',
          sourceId: orderId,
          docDate: docDate,
          docNo: docNo,
          refNo: 'POS-$orderId',
          partyName: party,
          partyTaxId: taxId,
          taxableBase: net,
          vatAmount: vat,
          grandTotal: grand,
          statusNote: r['docType']?.toString() ?? 'ภาษีขาย',
          eligible: true,
        ));
      }
    }

    double inputPurchaseBase = 0.0;
    double inputVat = 0.0;
    int eligibleInputCount = 0;
    int pendingInputCount = 0;
    double pendingInputGross = 0.0;
    int disallowedInputCount = 0;
    double disallowedInputGross = 0.0;

    for (final r in poRows) {
      final poId = _asInt(r['poId']);
      final grand = round2(_asDouble(r['grandTotal']));
      final poDate = _parseDate(r['poDate']) ?? start;
      final taxDate = _parseDate(r['taxInvoiceDate']);
      final invNo = (r['supplierInvoiceNo']?.toString() ?? '').trim();
      final internalNo = r['internalPoNo']?.toString() ?? 'PO-$poId';
      final party = r['supplierName']?.toString() ?? '-';
      final taxId = r['supplierTaxId']?.toString() ?? '';
      final vatType = r['vatType'] == null ? null : _asInt(r['vatType']);
      final isDisallowed = _asInt(r['isDisallowedVat']) == 1;

      if (isDisallowed) {
        disallowedInputCount++;
        disallowedInputGross = round2(disallowedInputGross + grand);
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'PO',
          sourceId: poId,
          docDate: taxDate ?? poDate,
          docNo: invNo.isNotEmpty ? invNo : internalNo,
          refNo: internalNo,
          partyName: party,
          partyTaxId: taxId,
          taxableBase: 0,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: 'ภาษีซื้อต้องห้าม (ม.82/5)',
          eligible: false,
        ));
        continue;
      }

      if (vatType == 2) {
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'PO',
          sourceId: poId,
          docDate: poDate,
          docNo: invNo.isNotEmpty ? invNo : internalNo,
          refNo: internalNo,
          partyName: party,
          partyTaxId: taxId,
          taxableBase: grand,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: 'บิลไม่มี VAT (No VAT)',
          eligible: false,
        ));
        continue;
      }

      final inSelectedMonth =
          taxDate != null && !taxDate.isBefore(start) && !taxDate.isAfter(end);

      if (invNo.isEmpty || taxDate == null || !inSelectedMonth) {
        pendingInputCount++;
        pendingInputGross = round2(pendingInputGross + grand);
        final reason = invNo.isEmpty
            ? 'ยังไม่มีเลขใบกำกับภาษีผู้ขาย'
            : taxDate == null
                ? 'ยังไม่ระบุวันที่ใบกำกับภาษี (ภ.พ.30)'
                : 'วันที่ใบกำกับ (${DateFormat('dd/MM/yyyy').format(taxDate)}) อยู่นอกเดือนที่เลือก';
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'PO',
          sourceId: poId,
          docDate: taxDate ?? poDate,
          docNo: invNo.isNotEmpty ? invNo : internalNo,
          refNo: internalNo,
          partyName: party,
          partyTaxId: taxId,
          taxableBase: 0,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: reason,
          eligible: false,
        ));
        continue;
      }

      double base;
      double vat;
      if (r['netAmount'] != null && r['vatAmount'] != null) {
        base = round2(_asDouble(r['netAmount']));
        vat = round2(_asDouble(r['vatAmount']));
      } else {
        vat = round2(grand * 7 / 107);
        base = round2(grand - vat);
      }

      eligibleInputCount++;
      inputPurchaseBase = round2(inputPurchaseBase + base);
      inputVat = round2(inputVat + vat);
      inputItems.add(Pp30VatLineItem(
        sourceType: 'PO',
        sourceId: poId,
        docDate: taxDate,
        docNo: invNo,
        refNo: internalNo,
        partyName: party,
        partyTaxId: taxId,
        taxableBase: base,
        vatAmount: vat,
        grandTotal: grand,
        statusNote: 'ใบกำกับซื้อสินค้า (${r['status'] ?? 'RECEIVED'})',
        eligible: true,
      ));
    }

    for (final r in expenseRows) {
      final expId = _asInt(r['id']);
      final grand = round2(_asDouble(r['amount']));
      final expDate = _parseDate(r['expenseDate']) ?? start;
      final hasTax = _asInt(r['has_tax_invoice']) == 1;
      final isDisallowed = _asInt(r['is_disallowed_vat']) == 1;
      final taxDate = _parseDate(r['tax_invoice_date']);
      final taxNo = (r['tax_invoice_no']?.toString() ?? '').trim();
      final party = (r['supplier_name']?.toString() ?? '').trim().isNotEmpty
          ? r['supplier_name'].toString()
          : (r['title']?.toString() ?? '-');
      final taxId = r['supplier_tax_id']?.toString() ?? '';

      if (!hasTax) continue;
      if (isDisallowed) {
        disallowedInputCount++;
        disallowedInputGross = round2(disallowedInputGross + grand);
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'EXPENSE',
          sourceId: expId,
          docDate: taxDate ?? expDate,
          docNo: taxNo.isNotEmpty ? taxNo : 'EXP-$expId',
          refNo: 'EXP-$expId',
          partyName: party,
          partyTaxId: taxId,
          taxableBase: 0,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: 'ค่าใช้จ่าย: ภาษีซื้อต้องห้าม (ม.82/5)',
          eligible: false,
        ));
        continue;
      }

      final inSelectedMonth =
          taxDate != null && !taxDate.isBefore(start) && !taxDate.isAfter(end);
      if (taxNo.isEmpty || taxDate == null || !inSelectedMonth) {
        pendingInputCount++;
        pendingInputGross = round2(pendingInputGross + grand);
        excludedItems.add(Pp30VatLineItem(
          sourceType: 'EXPENSE',
          sourceId: expId,
          docDate: taxDate ?? expDate,
          docNo: taxNo.isNotEmpty ? taxNo : 'EXP-$expId',
          refNo: 'EXP-$expId',
          partyName: party,
          partyTaxId: taxId,
          taxableBase: 0,
          vatAmount: 0,
          grandTotal: grand,
          statusNote: 'ค่าใช้จ่าย: เลขที่/วันที่ใบกำกับไม่ครบหรือไม่ตรงเดือนภาษี',
          eligible: false,
        ));
        continue;
      }

      double base;
      double vat;
      if (r['vat_base_amount'] != null && r['vat_amount'] != null) {
        base = round2(_asDouble(r['vat_base_amount']));
        vat = round2(_asDouble(r['vat_amount']));
      } else {
        vat = round2(grand * 7 / 107);
        base = round2(grand - vat);
      }
      eligibleInputCount++;
      inputPurchaseBase = round2(inputPurchaseBase + base);
      inputVat = round2(inputVat + vat);
      inputItems.add(Pp30VatLineItem(
        sourceType: 'EXPENSE',
        sourceId: expId,
        docDate: taxDate,
        docNo: taxNo,
        refNo: 'EXP-$expId',
        partyName: party,
        partyTaxId: taxId,
        taxableBase: base,
        vatAmount: vat,
        grandTotal: grand,
        statusNote: 'ค่าใช้จ่าย: ${r['title'] ?? ''}',
        eligible: true,
      ));
    }

    final netOutputVat =
        round2(outputVat - salesReturnVat + ledger.manualSalesAdjVat);
    final netInputVat = round2(inputVat + ledger.manualPurchaseAdjVat);
    final totalCreditAvailable = round2(netInputVat + ledger.openingCreditVat);
    final diff = round2(netOutputVat - totalCreditAvailable);
    final taxPayable = diff > 0 ? diff : 0.0;
    final excessCarryForward = diff < 0 ? round2(-diff) : 0.0;

    return Pp30Summary(
      year: year,
      month: month,
      periodStart: start,
      periodEnd: end,
      paperDeadline: paperDeadline,
      eFilingDeadline: eFilingDeadline,
      outputSalesBase: outputSalesBase,
      outputVat: outputVat,
      salesReturnBase: salesReturnBase,
      salesReturnVat: salesReturnVat,
      manualSalesAdjVat: ledger.manualSalesAdjVat,
      netOutputVat: netOutputVat,
      inputPurchaseBase: inputPurchaseBase,
      inputVat: inputVat,
      manualPurchaseAdjVat: ledger.manualPurchaseAdjVat,
      netInputVat: netInputVat,
      openingCreditVat: ledger.openingCreditVat,
      totalCreditAvailable: totalCreditAvailable,
      taxPayable: taxPayable,
      excessCarryForward: excessCarryForward,
      verifiedSalesCount: verifiedSalesCount,
      unverifiedSalesCount: unverifiedSalesCount,
      unverifiedSalesGross: unverifiedSalesGross,
      pendingTaxInvoiceCount: pendingTaxInvoiceCount,
      cancelledTaxInvoiceCount: cancelledTaxInvoiceCount,
      eligibleInputCount: eligibleInputCount,
      pendingInputCount: pendingInputCount,
      pendingInputGross: pendingInputGross,
      disallowedInputCount: disallowedInputCount,
      disallowedInputGross: disallowedInputGross,
      openClaimsCount: openClaimsCount,
      ledger: ledger,
      outputItems: outputItems,
      inputItems: inputItems,
      excludedItems: excludedItems,
    );
  }

  static int _asInt(dynamic v) => int.tryParse(v?.toString() ?? '0') ?? 0;

  static double _asDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }
}

class Pp30Service {
  final MySQLService _db;
  Pp30Service({MySQLService? db}) : _db = db ?? MySQLService();

  String ymFor(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  Future<Pp30MonthlyLedgerEntry> loadLedger(int year, int month) async {
    if (!_db.isConnected()) await _db.connect();
    await _db.ensurePp30MonthlyLedgerSchema();
    final ym = ymFor(year, month);
    final rows = await _db.query(
      'SELECT * FROM pp30_monthly_ledger WHERE ym = :ym LIMIT 1',
      {'ym': ym},
    );
    if (rows.isEmpty) return Pp30MonthlyLedgerEntry(ym: ym);
    final r = rows.first;
    return Pp30MonthlyLedgerEntry(
      ym: ym,
      openingCreditVat: double.tryParse('${r['opening_credit_vat'] ?? 0}') ?? 0,
      manualSalesAdjVat:
          double.tryParse('${r['manual_sales_adj_vat'] ?? 0}') ?? 0,
      manualPurchaseAdjVat:
          double.tryParse('${r['manual_purchase_adj_vat'] ?? 0}') ?? 0,
      filingStatus: r['filing_status']?.toString() ?? 'DRAFT',
      filedAt: r['filed_at'] != null
          ? DateTime.tryParse(r['filed_at'].toString())
          : null,
      note: r['note']?.toString() ?? '',
    );
  }

  Future<void> saveLedger(Pp30MonthlyLedgerEntry entry) async {
    if (!_db.isConnected()) await _db.connect();
    await _db.ensurePp30MonthlyLedgerSchema();
    await _db.execute('''
      INSERT INTO pp30_monthly_ledger (
        ym, opening_credit_vat, manual_sales_adj_vat, manual_purchase_adj_vat,
        filing_status, filed_at, note
      ) VALUES (
        :ym, :opening, :salesAdj, :purchaseAdj, :status, :filedAt, :note
      ) ON DUPLICATE KEY UPDATE
        opening_credit_vat = VALUES(opening_credit_vat),
        manual_sales_adj_vat = VALUES(manual_sales_adj_vat),
        manual_purchase_adj_vat = VALUES(manual_purchase_adj_vat),
        filing_status = VALUES(filing_status),
        filed_at = VALUES(filed_at),
        note = VALUES(note)
    ''', {
      'ym': entry.ym,
      'opening': Pp30Calculator.round2(entry.openingCreditVat),
      'salesAdj': Pp30Calculator.round2(entry.manualSalesAdjVat),
      'purchaseAdj': Pp30Calculator.round2(entry.manualPurchaseAdjVat),
      'status': entry.filingStatus,
      'filedAt': entry.filedAt?.toIso8601String().split('T').first,
      'note': entry.note,
    });
  }

  Future<Pp30Summary> buildMonthlySummary(int year, int month) async {
    if (!_db.isConnected()) await _db.connect();
    await _db.ensurePurchaseOrderColumns();
    await _db.ensurePp30MonthlyLedgerSchema();

    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0, 23, 59, 59);
    final ledger = await loadLedger(year, month);

    final orderCols = await _db.query('SHOW COLUMNS FROM `order`');
    final hasBillEntity = orderCols.any((c) => c['Field'] == 'bill_entity');
    final entityFilter = hasBillEntity
        ? "AND COALESCE(o.bill_entity, 'COMPANY') = 'COMPANY'"
        : '';
    final hasSnapshot =
        (await _db.query("SHOW TABLES LIKE 'order_audit_snapshot'")).isNotEmpty;
    final hasTaxInvoices =
        (await _db.query("SHOW TABLES LIKE 'tax_invoices'")).isNotEmpty;

    final snapshotJoin = hasSnapshot
        ? 'LEFT JOIN order_audit_snapshot audit ON audit.order_id = o.id AND audit.grand_total = o.grandTotal'
        : '';
    final tiJoin = hasTaxInvoices
        ? '''LEFT JOIN tax_invoices ti ON ti.id = (
            SELECT MAX(t.id) FROM tax_invoices t
            WHERE t.order_id = o.id AND t.is_cancelled = 0 AND t.status = 'COMPLETED'
          )'''
        : '';
    final tiInvoiceSelect = hasTaxInvoices
        ? "COALESCE(ti.invoice_number, CONCAT('POS-', o.id))"
        : "CONCAT('POS-', o.id)";
    final tiNameSelect = hasTaxInvoices
        ? "COALESCE(ti.customer_name, c.firstName, 'ลูกค้าทั่วไป')"
        : "COALESCE(c.firstName, 'ลูกค้าทั่วไป')";
    final tiTaxIdSelect = hasTaxInvoices
        ? "COALESCE(ti.customer_tax_id, c.taxId, '')"
        : "COALESCE(c.taxId, '')";
    final netSelect = (hasTaxInvoices && hasSnapshot)
        ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.total_before_vat ELSE audit.net_amount END'
        : hasTaxInvoices
            ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.total_before_vat ELSE NULL END'
            : hasSnapshot
                ? 'audit.net_amount'
                : 'NULL';
    final vatSelect = (hasTaxInvoices && hasSnapshot)
        ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.vat_amount ELSE audit.vat_amount END'
        : hasTaxInvoices
            ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.vat_amount ELSE NULL END'
            : hasSnapshot
                ? 'audit.vat_amount'
                : 'NULL';
    final docTypeSelect = hasTaxInvoices
        ? "CASE WHEN ti.id IS NULL THEN 'บิล POS' ELSE 'ใบกำกับเต็มรูป' END"
        : "'บิล POS'";

    final orderRows = await _db.query('''
      SELECT o.id AS orderId, o.createdAt AS invoiceDate,
        $tiInvoiceSelect AS invoiceNo,
        $tiNameSelect AS customerName,
        $tiTaxIdSelect AS customerTaxId,
        $netSelect AS netAmount,
        $vatSelect AS vatAmount,
        o.grandTotal AS grandTotal,
        $docTypeSelect AS docType
      FROM `order` o
      LEFT JOIN customer c ON c.id = o.customerId
      $tiJoin
      $snapshotJoin
      WHERE o.createdAt BETWEEN :start AND :end
        AND o.status IN ('COMPLETED', 'UNPAID', 'PAID')
        $entityFilter
      ORDER BY o.createdAt ASC, o.id ASC
    ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});

    int pendingTiCount = 0;
    int cancelledTiCount = 0;
    if (hasTaxInvoices) {
      final tiStats = await _db.query('''
        SELECT
          SUM(CASE WHEN status = 'PENDING' AND is_cancelled = 0 THEN 1 ELSE 0 END) AS pendingCnt,
          SUM(CASE WHEN is_cancelled = 1 THEN 1 ELSE 0 END) AS cancelledCnt
        FROM tax_invoices
        WHERE created_at BETWEEN :start AND :end
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      if (tiStats.isNotEmpty) {
        pendingTiCount =
            int.tryParse('${tiStats.first['pendingCnt'] ?? 0}') ?? 0;
        cancelledTiCount =
            int.tryParse('${tiStats.first['cancelledCnt'] ?? 0}') ?? 0;
      }
    }

    final poCols = await _db.query('SHOW COLUMNS FROM purchase_order');
    bool hasPoCol(String name) => poCols.any((c) => c['Field'] == name);
    final poEntityFilter = hasPoCol('owner_type')
        ? "AND COALESCE(po.owner_type, 'COMPANY') = 'COMPANY'"
        : '';
    final taxDateSel = hasPoCol('tax_invoice_date') ? 'po.tax_invoice_date' : 'NULL';
    final invSel = hasPoCol('supplierInvoiceNo') ? "COALESCE(po.supplierInvoiceNo, '')" : "''";
    final vatTypeSel = hasPoCol('vatType') ? 'po.vatType' : 'NULL';
    final netSel = hasPoCol('vat_base_amount') ? 'po.vat_base_amount' : 'NULL';
    final vatSel = hasPoCol('vat_amount') ? 'po.vat_amount' : 'NULL';
    final disSel = hasPoCol('is_disallowed_vat') ? 'COALESCE(po.is_disallowed_vat, 0)' : '0';
    final poDateFilter = hasPoCol('tax_invoice_date')
        ? '((po.tax_invoice_date BETWEEN :startDate AND :endDate) OR (po.tax_invoice_date IS NULL AND po.createdAt BETWEEN :start AND :end))'
        : '(po.createdAt BETWEEN :start AND :end)';

    final poRows = await _db.query('''
      SELECT po.id AS poId, po.createdAt AS poDate,
        $taxDateSel AS taxInvoiceDate,
        $invSel AS supplierInvoiceNo,
        COALESCE(po.documentNo, CONCAT('PO-', LPAD(po.id, 5, '0'))) AS internalPoNo,
        COALESCE(s.name, '-') AS supplierName,
        COALESCE(s.taxId, '') AS supplierTaxId,
        po.status AS status,
        $vatTypeSel AS vatType,
        $netSel AS netAmount,
        $vatSel AS vatAmount,
        $disSel AS isDisallowedVat,
        po.totalAmount AS grandTotal
      FROM purchase_order po
      LEFT JOIN supplier s ON s.id = po.supplierId
      WHERE po.status IN ('RECEIVED', 'COMPLETED', 'PARTIAL')
        $poEntityFilter
        AND $poDateFilter
      ORDER BY COALESCE($taxDateSel, DATE(po.createdAt)) ASC, po.id ASC
    ''', {
      'start': start.toIso8601String(),
      'end': end.toIso8601String(),
      'startDate': DateFormat('yyyy-MM-dd').format(start),
      'endDate': DateFormat('yyyy-MM-dd').format(end),
    });

    final expCols = await _db.query('SHOW COLUMNS FROM expense');
    bool hasExpCol(String name) => expCols.any((c) => c['Field'] == name);
    List<Map<String, dynamic>> expenseRows = const [];
    if (hasExpCol('has_tax_invoice')) {
      final expOwnerFilter = hasExpCol('owner_type')
          ? "AND COALESCE(owner_type, 'COMPANY') = 'COMPANY'"
          : '';
      expenseRows = await _db.query('''
        SELECT id, title, amount, expenseDate, has_tax_invoice,
          tax_invoice_no, tax_invoice_date, supplier_name, supplier_tax_id,
          vat_base_amount, vat_amount, is_disallowed_vat
        FROM expense
        WHERE (type = 'EXPENSE' OR type IS NULL)
          AND has_tax_invoice = 1
          $expOwnerFilter
          AND ((tax_invoice_date BETWEEN :startDate AND :endDate)
            OR (tax_invoice_date IS NULL AND expenseDate BETWEEN :start AND :end))
        ORDER BY COALESCE(tax_invoice_date, DATE(expenseDate)) ASC, id ASC
      ''', {
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'startDate': DateFormat('yyyy-MM-dd').format(start),
        'endDate': DateFormat('yyyy-MM-dd').format(end),
      });
    }

    int openClaimsCount = 0;
    try {
      final claimRows = await _db.query('''
        SELECT COUNT(*) AS cnt FROM stock_claims
        WHERE created_at BETWEEN :start AND :end AND status != 'CANCELLED'
      ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      if (claimRows.isNotEmpty) {
        openClaimsCount = int.tryParse('${claimRows.first['cnt'] ?? 0}') ?? 0;
      }
    } catch (_) {}

    return Pp30Calculator.compute(
      year: year,
      month: month,
      orderRows: orderRows,
      poRows: poRows,
      expenseRows: expenseRows,
      ledger: ledger,
      pendingTaxInvoiceCount: pendingTiCount,
      cancelledTaxInvoiceCount: cancelledTiCount,
      openClaimsCount: openClaimsCount,
    );
  }

  Future<double> loadPreviousMonthCarryForward(int year, int month) async {
    final prevMonth = month == 1 ? 12 : month - 1;
    final prevYear = month == 1 ? year - 1 : year;
    final prev = await buildMonthlySummary(prevYear, prevMonth);
    return math.max(0.0, prev.excessCarryForward);
  }

  Future<File> exportPp30Excel(Pp30Summary summary) async {
    final excel = Excel.createExcel();
    final settings = SettingsService();
    final df = DateFormat('dd/MM/yyyy');
    final periodText =
        '${df.format(summary.periodStart)} - ${df.format(summary.periodEnd)}';

    final sumSheet = excel['สรุป_ภพ30'];
    try {
      excel.delete('Sheet1');
    } catch (_) {}
    sumSheet.appendRow([TextCellValue('แบบสรุปภาษีมูลค่าเพิ่ม ภ.พ.30 (ฉบับเตรียมตรวจสอบ) — ${settings.shopName}')]);
    sumSheet.appendRow([TextCellValue('งวดภาษี: $periodText | กำหนดยื่นกระดาษ: ${df.format(summary.paperDeadline)} | e-Filing: ${df.format(summary.eFilingDeadline)}')]);
    sumSheet.appendRow([
      TextCellValue('ลำดับ'),
      TextCellValue('รายการตามแบบ ภ.พ.30'),
      TextCellValue('มูลค่าสินค้า/ฐานภาษี (บาท)'),
      TextCellValue('จำนวนภาษี (บาท)'),
      TextCellValue('หมายเหตุ'),
    ]);
    final rows = [
      ('1', 'ยอดขายที่ต้องเสียภาษี 7% (หักบิลคืน/ลดหนี้แล้ว)', summary.outputSalesBase - summary.salesReturnBase, summary.outputVat - summary.salesReturnVat, 'ยืนยัน ${summary.verifiedSalesCount} บิล / รอตรวจ ${summary.unverifiedSalesCount} บิล'),
      ('2', 'ปรับปรุงภาษีขายเพิ่ม/ลดด้วยมือ (CN/DN กระดาษ)', 0.0, summary.manualSalesAdjVat, summary.ledger.note),
      ('3', 'รวมภาษีขายสุทธิเดือนนี้ (ข้อ 5)', summary.outputSalesBase - summary.salesReturnBase, summary.netOutputVat, ''),
      ('4', 'ยอดซื้อที่มีสิทธิหักภาษีซื้อ (PO + ค่าใช้จ่ายบริษัท)', summary.inputPurchaseBase, summary.inputVat, 'พร้อมเคลม ${summary.eligibleInputCount} รายการ / รอตรวจ ${summary.pendingInputCount} รายการ'),
      ('5', 'ปรับปรุงภาษีซื้อเพิ่ม/ลดด้วยมือ (ลดหนี้ซื้อ/เคลม)', 0.0, summary.manualPurchaseAdjVat, 'มีรายการเคลมค้าง ${summary.openClaimsCount} รายการ'),
      ('6', 'ภาษีซื้อยกมาจากเดือนก่อน', 0.0, summary.openingCreditVat, ''),
      ('7', 'รวมภาษีซื้อทั้งสิ้นที่ใช้หักได้ (ข้อ 7 + ข้อ 10)', summary.inputPurchaseBase, summary.totalCreditAvailable, ''),
      ('8', summary.hasTaxPayable ? 'ภาษีที่ต้องชำระเพิ่มสุทธิ (ข้อ 11)' : 'ภาษีที่ชำระเกิน / ยกไปเครดิตเดือนถัดไป (ข้อ 12)', 0.0, summary.hasTaxPayable ? summary.taxPayable : summary.excessCarryForward, 'สถานะ: ${summary.ledger.filingStatus}'),
    ];
    for (final r in rows) {
      sumSheet.appendRow([
        TextCellValue(r.$1),
        TextCellValue(r.$2),
        DoubleCellValue(r.$3),
        DoubleCellValue(r.$4),
        TextCellValue(r.$5),
      ]);
    }

    void appendDetailSheet(String name, List<Pp30VatLineItem> items) {
      final s = excel[name];
      s.appendRow([TextCellValue('รายละเอียด $name งวด $periodText')]);
      s.appendRow([
        TextCellValue('ลำดับ'),
        TextCellValue('วันที่เอกสาร'),
        TextCellValue('เลขที่ใบกำกับ/เอกสาร'),
        TextCellValue('อ้างอิงภายใน'),
        TextCellValue('คู่ค้า / ลูกค้า'),
        TextCellValue('เลขผู้เสียภาษี 13 หลัก'),
        TextCellValue('ฐานภาษี (บาท)'),
        TextCellValue('VAT 7% (บาท)'),
        TextCellValue('ยอดรวม (บาท)'),
        TextCellValue('สถานะ / หมายเหตุ'),
      ]);
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        s.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(df.format(it.docDate)),
          TextCellValue(it.docNo),
          TextCellValue(it.refNo),
          TextCellValue(it.partyName),
          TextCellValue(it.partyTaxId),
          DoubleCellValue(it.taxableBase),
          DoubleCellValue(it.vatAmount),
          DoubleCellValue(it.grandTotal),
          TextCellValue(it.statusNote),
        ]);
      }
    }

    appendDetailSheet('ภาษีขาย_Output', summary.outputItems);
    appendDetailSheet('ภาษีซื้อ_Input', summary.inputItems);
    appendDetailSheet('รายการรอตรวจ_ต้องห้าม', summary.excludedItems);

    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/PP30_${ymFor(summary.year, summary.month)}_${const Uuid().v4()}.xlsx';
    final bytes = excel.save();
    if (bytes == null) {
      throw StateError('ไม่สามารถสร้างไฟล์ Excel ภ.พ.30 ได้');
    }
    final file = File(path);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}
