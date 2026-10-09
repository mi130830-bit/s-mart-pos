import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/services/sales/order_point_usage_service.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';

class Result implements IResultSet {
  Result(int changed) : affectedRows = BigInt.from(changed);
  @override
  final BigInt affectedRows;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class PointDb implements MySQLService {
  int used = 30, earned = 100, usage = 30, customer = 4, lotCustomer = 4;
  bool refunded = false, expired = false;
  int balance = 70;
  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? params]) async {
    if (sql.contains('FROM order_point_usage')) {
      final refundQuery = sql.contains('u.refunded_at IS NULL');
      if (refundQuery == refunded) return [];
      return [
        {
          'ledger_id': 1,
          'customer_id': customer,
          'points_used': usage,
          'lot_customer_id': lotCustomer,
          'lot_used': used
        }
      ];
    }
    return [
      {'id': customer}
    ];
  }

  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) async {
    final p = params ?? {};
    if (sql.startsWith('UPDATE point_ledger')) {
      final amount = int.parse(p['amount'].toString());
      if (sql.contains('points_used -')) {
        if (used < amount) return Result(0);
        used -= amount;
      } else {
        if (expired || earned - used < amount) return Result(0);
        used += amount;
      }
    } else if (sql.startsWith('UPDATE order_point_usage')) {
      refunded = sql.contains('refunded_at = NOW()');
    } else if (sql.startsWith('UPDATE customer')) {
      balance = expired ? 0 : earned - used;
    }
    return Result(1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('void refunds original usage once and restores balance', () async {
    final db = PointDb();
    final actual = OrderPointUsageService(db);
    expect(await actual.refundWithinTransaction(9), 30);
    expect(db.used, 0);
    expect(db.balance, 100);
    expect(db.refunded, isTrue);
    expect(await actual.refundWithinTransaction(9), 0);
    expect(db.balance, 100);
  });
  test('refund preserves lot expiry rather than inventing fresh points',
      () async {
    final db = PointDb()..expired = true;
    await OrderPointUsageService(db).refundWithinTransaction(9);
    expect(db.used, 0);
    expect(db.balance, 0);
    expect(db.expired, isTrue);
  });
  test('mismatched owner aborts before changing points', () async {
    final db = PointDb()..lotCustomer = 7;
    await expectLater(OrderPointUsageService(db).refundWithinTransaction(9),
        throwsStateError);
    expect(db.used, 30);
    expect(db.refunded, isFalse);
  });
  test('unvoid consumes refunded lots once', () async {
    final db = PointDb();
    final service = OrderPointUsageService(db);
    await service.refundWithinTransaction(9);
    await service.restoreWithinTransaction(9);
    expect(db.used, 30);
    expect(db.balance, 70);
    expect(db.refunded, isFalse);
    await service.restoreWithinTransaction(9);
    expect(db.used, 30);
  });
  test('unvoid cannot reuse expired or subsequently spent points', () async {
    for (final expired in [false, true]) {
      final db = PointDb()
        ..refunded = true
        ..expired = expired
        ..used = 95;
      await expectLater(OrderPointUsageService(db).restoreWithinTransaction(9),
          throwsStateError);
      expect(db.refunded, isTrue);
      expect(db.used, 95);
    }
  });
}
