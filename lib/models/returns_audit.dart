import '../models/payment_record.dart';
import '../services/sales/payment_totals_service.dart';

double auditNumber(dynamic value) => double.tryParse('$value') ?? 0;
String auditText(dynamic value) => value?.toString() ?? '';

class ReturnAuditBill {
  ReturnAuditBill(this.header, this.items, this.payments);
  final Map<String, dynamic> header;
  final List<Map<String, dynamic>> items;
  final List<PaymentRecord> payments;
  int get id => int.parse('${header['id']}');
  String get number => auditText(header['orderNumber']).isEmpty
      ? '#$id'
      : '${header['orderNumber']}';
  String get status => auditText(header['status']).toUpperCase();
  bool get active => ['COMPLETED', 'UNPAID', 'PAID'].contains(status);
  List<Map<String, dynamic>> get returns =>
      items.where((i) => auditNumber(i['quantity']) < 0).toList();
  bool get unlinked =>
      returns.any((i) => auditNumber(i['original_order_item_id']) <= 0);
  bool get snapshotValid =>
      header['auditGrand'] != null &&
      (auditNumber(header['auditGrand']) - auditNumber(header['grandTotal']))
              .abs() <
          0.005 &&
      (auditNumber(header['auditDiscount']) -
                  auditNumber(header['discount']))
              .abs() <
          0.005 &&
      auditNumber(header['auditCount']) == items.length &&
      items.every((i) =>
          i['auditQuantity'] !=
              null &&
          (auditNumber(i['auditQuantity']) -
                      auditNumber(i['quantity']))
                  .abs() <
              0.00001 &&
          (auditNumber(i['auditTotal']) - auditNumber(i['total'])).abs() <
              0.00001 &&
          (auditNumber(i['auditFactor']) - auditNumber(i['conversionFactor']))
                  .abs() <
              0.00001);
  double get returnValue =>
      returns.fold(0, (s, i) => s + auditNumber(i['total']).abs());
  double get purchases =>
      items
          .where((i) => auditNumber(i['quantity']) > 0)
          .fold<double>(0, (s, i) => s + auditNumber(i['total'])) -
      auditNumber(header['discount']);
  Map<String, double> get tenders => payments.isEmpty
      ? <String, double>{}
      : PaymentTotalsService.netPayments(
          payments,
          auditNumber(header['changeAmount']),
          auditNumber(header['grandTotal']));
  double out(String method) =>
      -(tenders[method] ?? 0.0).clamp(double.negativeInfinity, 0.0);
  double get refund => out('CASH') + out('TRANSFER');
  double get credit => out('CREDIT');
  double get collected =>
      (tenders['CASH'] ?? 0).clamp(0, double.infinity) +
      (tenders['TRANSFER'] ?? 0).clamp(0, double.infinity);
  double? gp(bool returnItems) {
    if (!snapshotValid) return null;
    final lines =
        items.where((i) => (auditNumber(i['quantity']) < 0) == returnItems);
    if (lines.any((i) => i['auditCost'] == null || i['auditNet'] == null)) {
      return null;
    }
    return lines.fold<double>(0,
        (s, i) => s + auditNumber(i['auditNet']) - auditNumber(i['auditCost']));
  }

  double? get netGp =>
      gp(true) == null || gp(false) == null ? null : gp(true)! + gp(false)!;
  String get references => returns
      .map((i) {
        final number = auditText(i['original_order_number']);
        return number.isNotEmpty
            ? number
            : (i['original_order_id'] == null
                ? 'ไม่มีบิลอ้างอิง'
                : '#${i['original_order_id']}');
      })
      .toSet()
      .join(', ');
  List<String> get issues => [
        if (unlinked) 'มีรายการไม่มีบิลอ้างอิง',
        if (returns.any((i) => auditText(i['return_reason']).trim().isEmpty))
          'ไม่ระบุเหตุผล',
        if (unlinked &&
            returns.any((i) =>
                auditNumber(i['original_order_item_id']) <= 0 &&
                i['approvedBy'] == null))
          'ไม่ระบุผู้อนุมัติ',
        if (header['auditGrand'] == null) 'หลักฐานผู้อนุมัติเดิมยังไม่ยืนยัน',
        if (payments.isEmpty) 'ไม่มีรายละเอียดช่องทางชำระ',
        if (tenders.containsKey('UNKNOWN')) 'มีช่องทางชำระไม่ระบุ',
        if (!snapshotValid || netGp == null) 'ข้อมูล GP ไม่ครบ',
        if (!active && !['VOID', 'CANCELLED'].contains(status))
          'สถานะนอกยอดสรุป',
      ];
}

class ReturnAuditFilter {
  const ReturnAuditFilter(
      {this.search = '',
      this.link = 'all',
      this.status = 'active',
      this.operatorId,
      this.approverId,
      this.reviewOnly = false});
  final String search, link, status;
  final String? operatorId, approverId;
  final bool reviewOnly;
  List<ReturnAuditBill> apply(List<ReturnAuditBill> bills) => bills.where((b) {
        if (status == 'active' && !b.active) return false;
        if (status == 'void' && !['VOID', 'CANCELLED'].contains(b.status)) {
          return false;
        }
        if (link == 'linked' && b.unlinked || link == 'unlinked' && !b.unlinked) {
          return false;
        }
        if (operatorId != null && '${b.header['userId']}' != operatorId) {
          return false;
        }
        if (approverId != null &&
            !b.returns.any((i) => '${i['approvedBy']}' == approverId)) {
          return false;
        }
        if (reviewOnly && b.issues.isEmpty) return false;
        final text = '${b.number} ${b.header['customerName']} ${b.references}'
            .toLowerCase();
        return text.contains(search.trim().toLowerCase());
      }).toList();
}
