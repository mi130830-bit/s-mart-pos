import '../../models/payment_record.dart';
import '../mysql_service.dart';

class PaymentTotalsService {
  PaymentTotalsService(this.db);
  final MySQLService db;

  static bool isCreditMethod(String value) {
    final key = value.trim().toUpperCase();
    return key.contains('CREDIT') ||
        key.contains('เงินเชื่อ') ||
        key.contains('ลงบัญชี');
  }

  static String method(String value) {
    final key = value.trim().toUpperCase();
    if (key == 'CASH' || key == 'เงินสด') return 'CASH';
    if (isCreditMethod(value)) return 'CREDIT';
    if (['QR', 'PROMPTPAY', 'TRANSFER', 'CARD', 'โอน', 'โอนเงิน', 'บัตรเครดิต']
        .contains(key)) {
      return 'TRANSFER';
    }
    return 'UNKNOWN';
  }

  static double received(List<PaymentRecord> payments) => payments
      .where((p) => method(p.method) != 'CREDIT')
      .fold(0.0, (sum, p) => sum + p.amount);

  static double change(double grandTotal, double received) =>
      grandTotal < 0 ? 0 : (received - grandTotal).clamp(0.0, double.infinity);

  // Aggregate cash before subtracting change once, even with multiple tenders.
  static Map<String, double> netPayments(
      List<PaymentRecord> payments, double changeAmount, double grandTotal) {
    final totals = <String, double>{};
    for (final payment in payments) {
      final key = method(payment.method);
      totals[key] = (totals[key] ?? 0) + payment.amount;
    }
    if (grandTotal >= 0 && changeAmount > 0) {
      if ((totals['CASH'] ?? 0) < changeAmount - 0.01) {
        // Do not silently attribute undocumented cash change to a bank account.
        totals['UNKNOWN'] = (totals['UNKNOWN'] ?? 0) - changeAmount;
      } else {
        totals['CASH'] = totals['CASH']! - changeAmount;
      }
    }
    return totals;
  }

  Future<List<Map<String, dynamic>>> byOrder(
      DateTime start, DateTime end, {bool strictLegacy = false}) async {
    if (!db.isConnected()) await db.connect();
    final rows = await db.query('''
      SELECT o.id, o.grandTotal, o.received, o.changeAmount, o.paymentMethod, o.status,
             op.id AS paymentId, op.paymentMethod AS tenderMethod, op.amount
      FROM `order` o LEFT JOIN order_payment op ON op.orderId = o.id
      WHERE o.createdAt BETWEEN :start AND :end
        AND o.status IN ('COMPLETED', 'UNPAID', 'PAID')
      ORDER BY o.id, op.id
    ''', {'start': start.toIso8601String(), 'end': end.toIso8601String()});
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      groups.putIfAbsent(row['id'].toString(), () => []).add(row);
    }
    double number(dynamic value) => double.tryParse('$value') ?? 0;
    return groups.values.map((group) {
      final first = group.first;
      final grand = number(first['grandTotal']);
      final tenders = group
          .where((r) => r['paymentId'] != null)
          .map((r) => PaymentRecord(
              method: '${r['tenderMethod']}', amount: number(r['amount'])))
          .toList();
      final Map<String, double> totals;
      if (tenders.isEmpty) {
        // Legacy single-method bills remain readable; mixed bills need review.
        final legacyMethod = method('${first['paymentMethod']}');
        if (strictLegacy && first['status'] == 'UNPAID' && legacyMethod != 'CREDIT') {
          throw StateError('บิล #${first['id']} ค้างชำระและไม่มีรายละเอียดรับเงิน');
        }
        totals = {legacyMethod: grand};
      } else {
        totals = netPayments(tenders, number(first['changeAmount']), grand);
      }
      return <String, dynamic>{
        'id': first['id'],
        'grandTotal': grand,
        'totals': totals
      };
    }).toList();
  }
}
