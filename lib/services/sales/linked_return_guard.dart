import '../../models/order_item.dart';
import '../mysql_service.dart';

/// Runs only inside the caller's transaction, for checkout and unvoid alike.
class LinkedReturnGuard {
  LinkedReturnGuard(this.db);
  final MySQLService db;
  double _number(dynamic v) => double.tryParse('$v') ?? 0;

  Future<void> preventSourceCancellation(int orderId) async {
    final links = await db.query('''SELECT r.id FROM orderitem r
      JOIN `order` o ON o.id = r.orderId
      LEFT JOIN orderitem src ON src.id = r.original_order_item_id
      WHERE (r.original_order_id = :sourceId OR src.orderId = :sourceId
        OR o.return_reference_order_id = :sourceId)
        AND r.quantity < 0 AND o.id <> :sourceId
        AND o.status NOT IN ('VOID', 'CANCELLED')
      LIMIT 1 FOR UPDATE''', {'sourceId': orderId});
    if (links.isNotEmpty) {
      throw StateError(
          'บิลนี้มีรายการคืนอ้างอิงอยู่ กรุณายกเลิกบิลคืนที่เกี่ยวข้องก่อน');
    }
  }

  Future<void> validate(List<OrderItem> cart) async {
    final items = cart
        .where((i) =>
            i.quantity.toDouble() < 0 && (i.originalOrderItemId ?? 0) > 0)
        .toList()
      ..sort(
          (a, b) => a.originalOrderItemId!.compareTo(b.originalOrderItemId!));
    final pendingQty = <int, double>{};
    final pendingAmount = <int, double>{};
    for (final item in items) {
      final origId = item.originalOrderItemId!;
      final originals = await db.query(
          '''SELECT id, orderId, productId, quantity, total, conversionFactor
        FROM orderitem WHERE id = :origId FOR UPDATE''', {'origId': origId});
      if (originals.isEmpty) {
        throw StateError('ไม่พบรายการสินค้าต้นทาง #$origId');
      }
      final original = originals.first;
      final orderId = int.tryParse('${original['orderId']}') ?? 0;
      final qty = _number(original['quantity']);
      final total = _number(original['total']);
      if (int.tryParse('${original['productId']}') != item.productId ||
          orderId != item.originalOrderId ||
          qty <= 0 ||
          (_number(original['conversionFactor'] ?? 1) - item.conversionFactor)
                  .abs() >
              0.00001) {
        throw StateError('สินค้า หน่วยนับ และบิลอ้างอิงไม่ตรงกับรายการต้นทาง');
      }
      final orders = await db.query(
          '''SELECT id, status FROM `order` WHERE id = :origOrderId FOR UPDATE''',
          {'origOrderId': orderId});
      if (orders.isEmpty) throw StateError('ไม่พบบิลต้นทาง');
      final status = '${orders.first['status']}'.toUpperCase();
      if (status == 'VOID' || status == 'CANCELLED') {
        throw StateError(
            'บิลต้นทาง #$orderId ถูกยกเลิกแล้ว ไม่สามารถทำรายการคืนได้');
      }
      if (!['COMPLETED', 'UNPAID', 'PAID'].contains(status)) {
        throw StateError('สถานะบิลต้นทางไม่อนุญาตให้คืน');
      }
      // A locking current read must follow the original-item lock. A plain SUM
      // can reuse an older REPEATABLE READ snapshot after waiting for a cashier.
      final previous = await db.query('''SELECT oi.quantity, oi.total
        FROM orderitem oi JOIN `order` o ON o.id = oi.orderId
        WHERE oi.original_order_item_id = :origId AND oi.quantity < 0
          AND o.status NOT IN ('VOID', 'CANCELLED') FOR UPDATE''',
          {'origId': origId});
      final priorQty = previous.fold<double>(pendingQty[origId] ?? 0,
          (sum, row) => sum + _number(row['quantity']).abs());
      final priorAmount = previous.fold<double>(pendingAmount[origId] ?? 0,
          (sum, row) => sum + _number(row['total']).abs());
      final returning = item.quantity.abs().toDouble();
      final refund = item.total.abs().toDouble();
      if (priorQty + returning > qty + 0.0001) {
        throw StateError(
            'รายการ "${item.productName}" คืนเกินจำนวนคงเหลือ (ซื้อ $qty, เคยคืน $priorQty, คืนได้สูงสุด ${(qty - priorQty).clamp(0.0, qty)} ชิ้น)');
      }
      if (priorAmount + refund > total + 0.05) {
        throw StateError(
            'ยอดเงินคืนรายการ "${item.productName}" เกินมูลค่าที่เหลือ');
      }
      pendingQty[origId] = (pendingQty[origId] ?? 0) + returning;
      pendingAmount[origId] = (pendingAmount[origId] ?? 0) + refund;
    }
  }
}
