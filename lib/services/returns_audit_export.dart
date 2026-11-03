import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../models/returns_audit.dart';

class ReturnsAuditExport {
  static Map<String, double> summary(List<ReturnAuditBill> bills) {
    final active = bills.where((b) => b.active).toList();
    return {
      'บิลที่มีการคืน': active.length.toDouble(),
      'มูลค่าสินค้าคืนตามรายการ': active.fold(0, (s, b) => s + b.returnValue),
      'ซื้อใหม่หลังส่วนลดบิล': active.fold(0, (s, b) => s + b.purchases),
      'คืนเงินสด': active.fold(0, (s, b) => s + b.out('CASH')),
      'คืนผ่านธนาคาร/บัตร': active.fold(0, (s, b) => s + b.out('TRANSFER')),
      'เงินรับเพิ่มสุทธิ': active.fold(0, (s, b) => s + b.collected),
      'เครดิตลดหนี้': active.fold(0, (s, b) => s + b.credit),
      'บิลไม่มีอ้างอิง': active.where((b) => b.unlinked).length.toDouble(),
      'บิลข้อมูล GP ไม่ครบ':
          active.where((b) => b.netGp == null).length.toDouble(),
      'บิลช่องทางชำระไม่ครบ': active
          .where((b) => b.payments.isEmpty || b.tenders.containsKey('UNKNOWN'))
          .length
          .toDouble(),
      if (active.every((b) => b.netGp != null))
        'ผลกระทบ GP สุทธิ': active.fold(0, (s, b) => s + b.netGp!),
    };
  }

  static Excel workbook(List<ReturnAuditBill> bills, DateTime start,
      DateTime end, DateTime generatedAt, String filters) {
    final book = Excel.createExcel();
    book.delete('Sheet1');
    final date = DateFormat('dd/MM/yyyy HH:mm');
    for (final name in ['สรุป', 'รายการคืน', 'ต้องตรวจสอบ', 'การชำระรายบิล']) {
      final sheet = book[name];
      sheet.appendRow([TextCellValue('ตรวจสอบการคืนสินค้า')]);
      sheet.appendRow([
        TextCellValue(
            'ช่วง ${date.format(start)} ถึง ${DateFormat('dd/MM/yyyy').format(end)}')
      ]);
      sheet.appendRow(
          [TextCellValue('ออกรายงาน ${date.format(generatedAt)} | $filters')]);
    }
    final summarySheet = book['สรุป'];
    summarySheet.appendRow([
      TextCellValue('ยอดสรุปไม่รวม VOID/CANCELLED และสถานะที่ยังไม่สำเร็จ')
    ]);
    summarySheet.appendRow([
      TextCellValue(
          'มูลค่าสินค้าตามรายการอาจยังไม่รวม VAT แยกจากเงินจ่ายคืนจริง')
    ]);
    for (final entry in summary(bills).entries) {
      summarySheet
          .appendRow([TextCellValue(entry.key), DoubleCellValue(entry.value)]);
    }
    final detail = book['รายการคืน'];
    detail.appendRow([
      for (final title in [
        'วันที่',
        'บิลคืน',
        'สถานะ',
        'ลูกค้า',
        'ผู้ทำรายการ',
        'สินค้า',
        'จำนวนคืน',
        'บิลต้นทาง',
        'เหตุผล',
        'ผู้อนุมัติ (ตามที่บันทึก)',
        'มูลค่าตามรายการ',
        'GP รายการ',
        'ตรวจสอบ'
      ])
        TextCellValue(title),
    ]);
    final review = book['ต้องตรวจสอบ'];
    review.appendRow([
      TextCellValue('บิล'),
      TextCellValue('สถานะ'),
      TextCellValue('ข้อสังเกต')
    ]);
    for (final bill in bills) {
      for (final item in bill.returns) {
        detail.appendRow([
          TextCellValue(auditText(bill.header['createdAt'])),
          TextCellValue(bill.number),
          TextCellValue(bill.status),
          TextCellValue(auditText(bill.header['customerName'])),
          TextCellValue(auditText(bill.header['operatorName'])),
          TextCellValue(auditText(item['productName'])),
          DoubleCellValue(auditNumber(item['quantity']).abs()),
          TextCellValue(auditText(item['original_order_number']).isNotEmpty
              ? '${item['original_order_number']}'
              : auditText(item['original_order_id'])),
          TextCellValue(auditText(item['return_reason'])),
          TextCellValue(item['approvedBy'] == null
              ? 'ไม่ระบุ'
              : '${item['approverName'] ?? '#${item['approvedBy']}'}'),
          DoubleCellValue(auditNumber(item['total']).abs()),
          if (bill.snapshotValid && item['auditCost'] != null)
            DoubleCellValue(
                auditNumber(item['auditNet']) - auditNumber(item['auditCost']))
          else
            TextCellValue('ข้อมูล GP ไม่ครบ'),
          TextCellValue(bill.issues.join('; ')),
        ]);
      }
      if (bill.issues.isNotEmpty) {
        review.appendRow([
          TextCellValue(bill.number),
          TextCellValue(bill.status),
          TextCellValue(bill.issues.join('; ')),
        ]);
      }
    }
    final billsSheet = book['การชำระรายบิล'];
    billsSheet.appendRow([
      for (final text in [
        'บิล',
        'สถานะ',
        'เงินสดจ่ายคืน',
        'ธนาคาร/บัตรจ่ายคืน',
        'เงินรับเพิ่มสุทธิ',
        'เครดิตลดหนี้',
        'ซื้อใหม่หลังส่วนลดบิล',
        'GP จากคืน',
        'GP ซื้อใหม่',
        'GP สุทธิ'
      ])
        TextCellValue(text)
    ]);
    for (final b in bills) {
      CellValue gp(double? value) => value == null
          ? TextCellValue('ข้อมูล GP ไม่ครบ')
          : DoubleCellValue(value);
      billsSheet.appendRow([
        TextCellValue(b.number),
        TextCellValue(b.status),
        DoubleCellValue(b.out('CASH')),
        DoubleCellValue(b.out('TRANSFER')),
        DoubleCellValue(b.collected),
        DoubleCellValue(b.credit),
        DoubleCellValue(b.purchases),
        gp(b.gp(true)),
        gp(b.gp(false)),
        gp(b.netGp)
      ]);
    }
    for (final sheet in book.tables.values) {
      for (var c = 0; c < sheet.maxColumns; c++) {
        sheet.setColumnWidth(c, c == 0 ? 26 : 30);
      }
    }
    book.setDefaultSheet('สรุป');
    return book;
  }
}
