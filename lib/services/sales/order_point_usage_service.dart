import '../mysql_service.dart';

/// Point debit allocation is persisted with the sale so a void can refund the
/// exact original lots once, preserving their original expiry dates.
class OrderPointUsageService {
  OrderPointUsageService(this.db);
  final MySQLService db;
  static bool _schemaReady = false;
  Future<void> ensureSchema() async {
    if (_schemaReady) return;
    await db.execute('''CREATE TABLE IF NOT EXISTS order_point_usage (
      order_id INT NOT NULL, ledger_id INT NOT NULL, customer_id INT NOT NULL,
      points_used INT NOT NULL, refunded_at DATETIME NULL,
      PRIMARY KEY(order_id, ledger_id), KEY idx_point_usage_customer(customer_id)
    ) ENGINE=InnoDB''');
    _schemaReady = true;
  }

  Future<void> restoreWithinTransaction(int orderId) async {
    await db.query('''SELECT c.id FROM customer c
      JOIN order_point_usage u ON u.customer_id = c.id
      WHERE u.order_id = :id ORDER BY c.id FOR UPDATE''', {'id': orderId});
    final usages = await db.query(
        '''SELECT u.ledger_id, u.customer_id, u.points_used,
      p.customer_id AS lot_customer_id FROM order_point_usage u
      LEFT JOIN point_ledger p ON p.id = u.ledger_id
      WHERE u.order_id = :id AND u.refunded_at IS NOT NULL FOR UPDATE''',
        {'id': orderId});
    for (final row in usages) {
      if (row['customer_id'].toString() != row['lot_customer_id'].toString()) {
        throw StateError('เจ้าของแต้มไม่ตรง กรุณาตรวจสอบ');
      }
      await db.query('SELECT id FROM customer WHERE id = :id FOR UPDATE',
          {'id': row['customer_id']});
      final changed = await db.execute(
          '''UPDATE point_ledger SET points_used = points_used + :amount
        WHERE id = :id AND points_earned - points_used >= :amount
        AND (expires_at IS NULL OR expires_at > NOW())''',
          {'id': row['ledger_id'], 'amount': row['points_used']});
      if (changed.affectedRows != BigInt.one) {
        throw StateError(
            'แต้มเดิมหมดอายุหรือถูกใช้แล้ว ไม่สามารถกู้คืนบิลส่วนลดแต้มนี้ได้');
      }
      await db.execute(
          'UPDATE order_point_usage SET refunded_at = NULL WHERE order_id = :id AND ledger_id = :lid',
          {'id': orderId, 'lid': row['ledger_id']});
      await db.execute('''UPDATE customer SET currentPoints = (
        SELECT COALESCE(SUM(points_earned - points_used), 0) FROM point_ledger
        WHERE customer_id = :id AND (expires_at IS NULL OR expires_at > NOW())) WHERE id = :id''',
          {'id': row['customer_id']});
    }
  }

  Future<int> refundWithinTransaction(int orderId) async {
    await db.query('''SELECT c.id FROM customer c
      JOIN order_point_usage u ON u.customer_id = c.id
      WHERE u.order_id = :id ORDER BY c.id FOR UPDATE''', {'id': orderId});
    final usages = await db.query(
        '''SELECT u.ledger_id, u.customer_id, u.points_used,
        p.customer_id AS lot_customer_id, p.points_used AS lot_used
      FROM order_point_usage u LEFT JOIN point_ledger p ON p.id = u.ledger_id
      WHERE u.order_id = :id AND u.refunded_at IS NULL FOR UPDATE''',
        {'id': orderId});
    var total = 0;
    final customers = <int>{};
    for (final row in usages) {
      final customerId = int.parse(row['customer_id'].toString());
      final amount = int.parse(row['points_used'].toString());
      if (row['customer_id'].toString() != row['lot_customer_id'].toString() ||
          int.parse(row['lot_used'].toString()) < amount) {
        throw StateError('บัญชีแต้มไม่ตรงกับรายการใช้แต้ม กรุณาตรวจสอบก่อนคืน');
      }
      await db.query('SELECT id FROM customer WHERE id = :id FOR UPDATE',
          {'id': customerId});
      final changed = await db.execute(
          'UPDATE point_ledger SET points_used = points_used - :amount WHERE id = :id AND points_used >= :amount',
          {'amount': amount, 'id': row['ledger_id']});
      if (changed.affectedRows != BigInt.one) {
        throw StateError('รายการแต้มเปลี่ยนแปลง กรุณาลองใหม่');
      }
      await db.execute(
          'UPDATE order_point_usage SET refunded_at = NOW() WHERE order_id = :id AND ledger_id = :lid AND refunded_at IS NULL',
          {'id': orderId, 'lid': row['ledger_id']});
      customers.add(customerId);
      total += amount;
    }
    for (final id in customers) {
      await db.execute('''UPDATE customer SET currentPoints = (
        SELECT COALESCE(SUM(points_earned - points_used), 0) FROM point_ledger
        WHERE customer_id = :id AND (expires_at IS NULL OR expires_at > NOW())) WHERE id = :id''',
          {'id': id});
    }
    return total;
  }
}
