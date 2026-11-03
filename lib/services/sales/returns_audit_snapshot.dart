import '../../models/order_item.dart';
import '../mysql_service.dart';

/// Immutable checkout evidence. Legacy orders deliberately have no snapshot.
class ReturnsAuditSnapshot {
  static Future<void> ensureSchema(MySQLService db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS order_audit_snapshot (
      order_id INT NOT NULL PRIMARY KEY,
      vat_mode VARCHAR(16) NOT NULL, vat_rate DECIMAL(7,4) NOT NULL,
      net_amount DECIMAL(15,2) NOT NULL, vat_amount DECIMAL(15,2) NOT NULL,
      rounding_amount DECIMAL(15,2) NOT NULL,
      grand_total DECIMAL(15,2) NOT NULL, bill_discount DECIMAL(15,4) NOT NULL,
      item_count INT NOT NULL, recorded_by INT NULL,
      created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
    ) ENGINE=InnoDB''');
    await db.execute('''CREATE TABLE IF NOT EXISTS order_item_audit_snapshot (
      order_item_id INT NOT NULL PRIMARY KEY, order_id INT NOT NULL,
      quantity DECIMAL(15,4) NOT NULL, line_total DECIMAL(15,4) NOT NULL,
      conversion_factor DECIMAL(15,4) NOT NULL,
      net_amount DECIMAL(15,2) NOT NULL, cost_amount DECIMAL(15,4) NULL,
      bill_discount DECIMAL(15,4) NOT NULL,
      approved_by INT NULL, INDEX idx_audit_order (order_id)
    ) ENGINE=InnoDB''');
  }

  static double money(double amount) => (amount * 100).round() / 100;

  static AuditAmounts calculate(List<OrderItem> items, double discount,
      double grandTotal, String mode, double rate) {
    if (!['none', 'included', 'excluded'].contains(mode) ||
        !rate.isFinite ||
        rate < 0 ||
        !grandTotal.isFinite ||
        !discount.isFinite ||
        discount < 0) {
      throw ArgumentError('Invalid audit VAT/discount');
    }
    final purchases = items.fold<double>(
        0,
        (sum, item) =>
            sum + (item.quantity.toDouble() > 0 ? item.total.toDouble() : 0));
    if (discount > purchases + 0.01) {
      throw ArgumentError('Audit discount exceeds purchases');
    }
    final discounts = List<double>.filled(items.length, 0);
    final purchaseIndices = <int>[
      for (var i = 0; i < items.length; i++)
        if (items[i].quantity.toDouble() > 0 && items[i].total.toDouble() > 0)
          i,
    ];
    final weights = {
      for (final i in purchaseIndices)
        i: (items[i].total.toDouble() * 10000).round()
    };
    final weightSum = weights.values.fold<int>(0, (s, w) => s + w);
    final cents = (discount * 100).round();
    if (weightSum > 0) {
      final shares = {
        for (final i in purchaseIndices) i: cents * weights[i]! ~/ weightSum
      };
      final ranked = List<int>.from(purchaseIndices)
        ..sort((a, b) {
          final cmp = (cents * weights[b]! % weightSum)
              .compareTo(cents * weights[a]! % weightSum);
          return cmp == 0 ? a.compareTo(b) : cmp;
        });
      final remainder = cents - shares.values.fold<int>(0, (s, v) => s + v);
      for (var r = 0; r < remainder; r++) {
        shares[ranked[r]] = shares[ranked[r]]! + 1;
      }
      for (final i in purchaseIndices) {
        discounts[i] = shares[i]! / 100;
      }
    }
    final base =
        items.fold<double>(0, (s, i) => s + i.total.toDouble()) - discount;
    // Owner policy: a no-VAT POS bill is recorded as VAT-inclusive, without
    // changing the amount charged to the customer.
    final included = mode != 'excluded';
    final net = money(included ? grandTotal / (1 + rate / 100) : base);
    final vat = money(included ? grandTotal - net : base * rate / 100);
    final nets = <double>[
      for (var i = 0; i < items.length; i++)
        money((items[i].total.toDouble() - discounts[i]) /
            (included ? (1 + rate / 100) : 1)),
    ];
    if (nets.isNotEmpty) {
      var remainderIndex = 0;
      for (var i = 1; i < nets.length; i++) {
        if (nets[i].abs() > nets[remainderIndex].abs()) remainderIndex = i;
      }
      nets[remainderIndex] = money(
          nets[remainderIndex] + net - nets.fold<double>(0, (s, n) => s + n));
    }
    return AuditAmounts(included ? 'included' : 'excluded', rate, net, vat,
        money(grandTotal - net - vat), nets, discounts);
  }
}

class AuditAmounts {
  const AuditAmounts(this.mode, this.rate, this.net, this.vat, this.rounding,
      this.lineNets, this.discounts);
  final String mode;
  final double rate, net, vat, rounding;
  final List<double> lineNets, discounts;
}
