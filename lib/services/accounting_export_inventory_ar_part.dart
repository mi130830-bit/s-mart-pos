part of 'accounting_export_service.dart';

extension _AccountingExportInventoryAr on AccountingExportService {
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
}
