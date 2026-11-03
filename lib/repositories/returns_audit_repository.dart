import '../models/returns_audit.dart';
import '../models/payment_record.dart';
import '../services/mysql_service.dart';

class ReturnsAuditRepository {
  ReturnsAuditRepository({MySQLService? db}) : _db = db ?? MySQLService();
  final MySQLService _db;

  Future<List<ReturnAuditBill>> load(
      DateTime start, DateTime endExclusive) async {
    if (!start.isBefore(endExclusive)) {
      throw ArgumentError('Invalid date range');
    }
    if (!_db.isConnected()) await _db.connect();
    final snapshots =
        (await _db.query("SHOW TABLES LIKE 'order_audit_snapshot'"))
                .isNotEmpty &&
            (await _db.query("SHOW TABLES LIKE 'order_item_audit_snapshot'"))
                .isNotEmpty;
    return _db.runExclusiveTransaction(() async {
      await _db
          .execute('START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY');
      try {
        final headers = await _db.query('''SELECT o.*, TRIM(CONCAT_WS(' ', c.firstName, c.lastName)) AS customerName,
          u.displayName AS operatorName,
          ${snapshots ? 's.grand_total AS auditGrand, s.bill_discount AS auditDiscount, s.item_count AS auditCount, s.vat_mode AS auditVatMode, s.vat_rate AS auditVatRate, s.net_amount AS auditNet, s.vat_amount AS auditVat, s.rounding_amount AS auditRounding' : 'NULL AS auditGrand'}
          FROM `order` o LEFT JOIN customer c ON c.id = o.customerId
          LEFT JOIN user u ON u.id = o.userId
          ${snapshots ? 'LEFT JOIN order_audit_snapshot s ON s.order_id = o.id' : ''}
          WHERE o.createdAt >= :start AND o.createdAt < :end
          AND EXISTS (SELECT 1 FROM orderitem r WHERE r.orderId = o.id AND r.quantity < 0)
          ORDER BY o.createdAt DESC, o.id DESC LIMIT 5001
        ''', {
          'start': start.toIso8601String(),
          'end': endExclusive.toIso8601String()
        });
        if (headers.length > 5000) {
          throw StateError('เกิน 5,000 บิล กรุณาลดช่วงวันที่');
        }
        if (headers.isEmpty) {
          await _db.execute('COMMIT');
          return <ReturnAuditBill>[];
        }
        final params = <String, dynamic>{};
        for (var i = 0; i < headers.length; i++) {
          params['id$i'] = headers[i]['id'];
        }
        final ids = params.keys.map((k) => ':$k').join(',');
        // Items and tenders are read separately: a multi-tender bill must not
        // multiply either its return value or its cash movement.
        final lines = await _db.query('''SELECT oi.*,
          ${snapshots ? 's.quantity AS auditQuantity, s.line_total AS auditTotal, s.conversion_factor AS auditFactor, s.net_amount AS auditNet, s.cost_amount AS auditCost, s.approved_by AS verifiedApprover' : 'NULL AS auditQuantity, NULL AS verifiedApprover'},
          u.displayName AS approverName
          FROM orderitem oi
          ${snapshots ? 'LEFT JOIN order_item_audit_snapshot s ON s.order_item_id = oi.id' : ''}
          LEFT JOIN user u ON u.id = ${snapshots ? 'COALESCE(s.approved_by, oi.return_approved_by)' : 'oi.return_approved_by'}
          WHERE oi.orderId IN ($ids) ORDER BY oi.id
        ''', params);
        final tenders = await _db.query('''SELECT orderId, paymentMethod, amount
          FROM order_payment WHERE orderId IN ($ids) ORDER BY id''', params);
        final byItem = <String, List<Map<String, dynamic>>>{};
        final byPayment = <String, List<PaymentRecord>>{};
        for (final line in lines) {
          line['approvedBy'] = line['auditQuantity'] != null
              ? line['verifiedApprover']
              : line['return_approved_by'];
          byItem.putIfAbsent('${line['orderId']}', () => []).add(line);
        }
        for (final tender in tenders) {
          byPayment.putIfAbsent('${tender['orderId']}', () => []).add(
              PaymentRecord(
                  method: '${tender['paymentMethod']}',
                  amount: auditNumber(tender['amount'])));
        }
        final bills = headers
            .map((h) => ReturnAuditBill(
                h, byItem['${h['id']}'] ?? [], byPayment['${h['id']}'] ?? []))
            .toList();
        await _db.execute('COMMIT');
        return bills;
      } catch (_) {
        await _db.execute('ROLLBACK');
        rethrow;
      }
    });
  }
}
