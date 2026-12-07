part of 'accounting_export_service.dart';

extension _AccountingExportTaxBooks on AccountingExportService {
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
  Future<File?> _buildSalesTaxReport(DateTime start, DateTime end) async {
    try {
      // ดึงจาก tax_invoices (ใบกำกับเต็มรูป) + orders ทั่วไป
      final orderCols = await _db.query('SHOW COLUMNS FROM `order`');
      final hasBillEntity = orderCols.any((c) => c['Field'] == 'bill_entity');
      final entityFilter = hasBillEntity
          ? "AND COALESCE(o.bill_entity, 'COMPANY') = 'COMPANY'"
          : '';
      final hasSnapshot = (await _db.query("SHOW TABLES LIKE 'order_audit_snapshot'")).isNotEmpty;
      final snapshotJoin = hasSnapshot
          ? 'LEFT JOIN order_audit_snapshot audit ON audit.order_id = o.id AND audit.grand_total = o.grandTotal'
          : '';
      final netSql = hasSnapshot
          ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.total_before_vat ELSE audit.net_amount END'
          : 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.total_before_vat ELSE NULL END';
      final vatSql = hasSnapshot
          ? 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.vat_amount ELSE audit.vat_amount END'
          : 'CASE WHEN ti.id IS NOT NULL AND ti.grand_total = o.grandTotal THEN ti.vat_amount ELSE NULL END';
      // Same order population/date/amount as SalesRepository.getSalesStatsByDateRange.
      // VAT comes only from checkout/tax_invoices evidence, never recomputed from today's rate.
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
          WHERE t.order_id = o.id AND t.is_cancelled = 0 AND t.status = 'COMPLETED'
        )
        $snapshotJoin
        WHERE o.createdAt BETWEEN :start AND :end
          AND o.status IN ('COMPLETED', 'UNPAID', 'PAID')
          $entityFilter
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
            WHERE t.order_id = o.id AND t.is_cancelled = 0 AND t.status = 'COMPLETED'
          )
          $snapshotJoin
          WHERE o.createdAt BETWEEN :start AND :end
            AND o.status NOT IN ('VOID', 'CANCELLED')
            $entityFilter
            AND EXISTS (SELECT 1 FROM orderitem oi WHERE oi.orderId = o.id AND oi.quantity < 0)
          ORDER BY o.createdAt, o.id
        ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
      } catch (_) {
        returnRows = [];
      }
      final returnSheet = excel['คืนสินค้าและลดหนี้ขาย'];
      _writeContext(returnSheet, start, end);
      returnSheet.appendRow([TextCellValue('บิลที่มีการรับคืนสินค้า (ยอดลบหักในชีตหลักแล้ว; ใช้ตรวจประกอบใบลดหนี้ Credit Note ม.86/10 ห้ามหักซ้ำ)')]);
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
  Future<File?> _buildPurchaseTaxReport(DateTime start, DateTime end) async {
    try {
      final poColumns = await _db.query('SHOW COLUMNS FROM purchase_order');
      final supplierColumns = await _db.query('SHOW COLUMNS FROM supplier');
      bool hasPoCol(String name) => poColumns.any((c) => c['Field'] == name);
      final invoiceSql = hasPoCol('supplierInvoiceNo')
          ? "COALESCE(po.supplierInvoiceNo, '')" : "''";
      final taxDateSql = hasPoCol('tax_invoice_date')
          ? 'po.tax_invoice_date' : 'NULL';
      final vatTypeSql = hasPoCol('vatType') ? 'po.vatType' : 'NULL';
      final vatBaseSql = hasPoCol('vat_base_amount') ? 'po.vat_base_amount' : 'NULL';
      final vatAmtSql = hasPoCol('vat_amount') ? 'po.vat_amount' : 'NULL';
      final disallowedSql = hasPoCol('is_disallowed_vat')
          ? 'COALESCE(po.is_disallowed_vat, 0)' : '0';
      final poEntityFilter = hasPoCol('owner_type')
          ? "AND COALESCE(po.owner_type, 'COMPANY') = 'COMPANY'" : '';
      final branchSql = supplierColumns.any((c) => c['Field'] == 'taxBranch')
          ? "COALESCE(s.taxBranch, '')" : "''";
      final rows = await _db.query('''
        SELECT
          po.createdAt AS poDate,
          $taxDateSql AS taxInvoiceDate,
          $invoiceSql AS supplierInvoiceNo,
          s.name AS supplierName,
          COALESCE(s.taxId, '') AS supplierTaxId,
          $branchSql AS supplierBranch,
          COALESCE(po.documentNo, CONCAT('PO-', LPAD(po.id, 5, '0'))) AS internalPoNo,
          $vatTypeSql AS vatType,
          $vatBaseSql AS netAmount,
          $vatAmtSql AS vatAmount,
          $disallowedSql AS isDisallowedVat,
          po.totalAmount AS grandTotal
        FROM purchase_order po
        LEFT JOIN supplier s ON po.supplierId = s.id
        WHERE po.createdAt BETWEEN :start AND :end
          AND po.status IN ('RECEIVED', 'COMPLETED')
          $poEntityFilter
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
        'ลำดับ', 'วันที่ใบกำกับ / สร้าง PO', 'เลขที่ใบกำกับภาษีผู้ขาย',
        'ชื่อผู้ขาย / ซัพพลายเออร์', 'เลขประจำตัวผู้เสียภาษี 13 หลัก',
        'สาขาผู้ขาย', 'เลขที่ PO ภายในร้าน',
        'ฐานภาษีตามเอกสาร', 'ภาษีซื้อที่ตรวจสอบแล้ว', 'ยอดตาม PO (บาท)',
        'หมายเหตุ',
      ]);

      double sumTotal = 0, sumVerifiedNet = 0, sumVerifiedVat = 0;
      bool anyVerifiedClaim = false;
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];

        final total = _toDouble(r['grandTotal']);
        sumTotal += total;

        final invNo = r['supplierInvoiceNo']?.toString().trim() ?? '';
        final noInvoice = invNo.isEmpty;
        final taxDate = r['taxInvoiceDate'];
        final vatType = int.tryParse('${r['vatType'] ?? ''}');
        final isDisallowed = (int.tryParse('${r['isDisallowedVat'] ?? 0}') ?? 0) == 1;
        final hasNet = r['netAmount'] != null;
        final hasVat = r['vatAmount'] != null;
        final canClaim = !noInvoice && taxDate != null && !isDisallowed && vatType != 2 && hasNet && hasVat;
        final netVal = canClaim ? _toDouble(r['netAmount']) : 0.0;
        final vatVal = canClaim ? _toDouble(r['vatAmount']) : 0.0;
        if (canClaim) {
          anyVerifiedClaim = true;
          sumVerifiedNet += netVal;
          sumVerifiedVat += vatVal;
        }
        final noteText = isDisallowed
            ? 'ภาษีซื้อต้องห้าม (ม.82/5): ห้ามขอคืน/หัก ภ.พ.30'
            : vatType == 2
                ? 'บิลไม่มี VAT (No VAT)'
                : noInvoice
                    ? 'ยังไม่มีเลขใบกำกับ: ไม่ใช่ภาษีซื้อที่ใช้สิทธิได้'
                    : taxDate == null
                        ? 'มีเลขที่แล้ว แต่ยังไม่ระบุวันที่ใบกำกับภาษี (ภ.พ.30)'
                        : canClaim
                            ? 'พร้อมใช้ประกอบตรวจ ภ.พ.30 (ตรวจใบกำกับจริงเทียบด้วย)'
                            : 'รอระบุยอดฐานภาษี/VAT ตามใบกำกับจริง';
        sheet.appendRow([
          TextCellValue('${i + 1}'),
          TextCellValue(_fmtDate(taxDate ?? r['poDate'])),
          TextCellValue(invNo),
          TextCellValue(r['supplierName']?.toString() ?? ''),
          TextCellValue(r['supplierTaxId']?.toString() ?? ''),
          TextCellValue(r['supplierBranch']?.toString() ?? ''),
          TextCellValue(r['internalPoNo']?.toString() ?? ''),
          canClaim ? DoubleCellValue(netVal) : TextCellValue('รอตรวจเอกสาร'),
          canClaim ? DoubleCellValue(vatVal) : TextCellValue('รอตรวจเอกสาร'),
          DoubleCellValue(total),
          TextCellValue(noteText),
        ]);
      }

      _writeSumRow(sheet, rows.length + 2, [
        '', '', '', '', '', '', 'รวมทั้งสิ้น',
        anyVerifiedClaim ? _nf.format(sumVerifiedNet) : 'ยังไม่ยืนยัน',
        anyVerifiedClaim ? _nf.format(sumVerifiedVat) : 'ยังไม่ยืนยัน',
        _nf.format(sumTotal),
        ''
      ]);

      final expColumns = await _db.query('SHOW COLUMNS FROM expense');
      bool hasExpCol(String name) => expColumns.any((c) => c['Field'] == name);
      final expExtraCols = [
        if (hasExpCol('has_tax_invoice')) 'has_tax_invoice',
        if (hasExpCol('tax_invoice_no')) 'tax_invoice_no',
        if (hasExpCol('tax_invoice_date')) 'tax_invoice_date',
        if (hasExpCol('vat_base_amount')) 'vat_base_amount',
        if (hasExpCol('vat_amount')) 'vat_amount',
        if (hasExpCol('is_disallowed_vat')) 'is_disallowed_vat',
      ];
      final expOwnerFilter = hasExpCol('owner_type')
          ? "AND COALESCE(owner_type, 'COMPANY') = 'COMPANY'" : '';
      final expSelectCols = ['id', 'title', 'amount', 'category', 'expenseDate', 'note', ...expExtraCols].join(', ');
      final expenses = await _db.query('''
        SELECT $expSelectCols
        FROM expense
        WHERE expenseDate BETWEEN :start AND :end
          AND (type = 'EXPENSE' OR type IS NULL)
          $expOwnerFilter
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
        final hasTax = row['has_tax_invoice'] == 1 || row['has_tax_invoice'] == true;
        final disallowed = row['is_disallowed_vat'] == 1 || row['is_disallowed_vat'] == true;
        final taxNo = row['tax_invoice_no']?.toString().trim() ?? '';
        final canClaimExp = hasTax && !disallowed && taxNo.isNotEmpty && row['tax_invoice_date'] != null && row['vat_amount'] != null;
        final expNote = disallowed
            ? 'ภาษีซื้อต้องห้าม (ม.82/5) | ${row['note'] ?? ''}'
            : canClaimExp
                ? 'ใบกำกับ $taxNo (${_fmtDate(row['tax_invoice_date'])}) | ${row['note'] ?? ''}'
                : '${row['note'] ?? ''}';
        expenseSheet.appendRow([TextCellValue('${i + 1}'), TextCellValue('${row['id'] ?? ''}'),
          TextCellValue(_fmtDate(row['expenseDate'])), TextCellValue('${row['title'] ?? ''}'),
          TextCellValue('${row['category'] ?? ''}'), DoubleCellValue(amount),
          canClaimExp ? DoubleCellValue(_toDouble(row['vat_base_amount'])) : TextCellValue('รอตรวจใบกำกับ'),
          canClaimExp ? DoubleCellValue(_toDouble(row['vat_amount'])) : TextCellValue('รอตรวจใบกำกับ'),
          TextCellValue(expNote)]);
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
}
