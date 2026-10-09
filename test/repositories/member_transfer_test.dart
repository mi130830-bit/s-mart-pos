import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/repositories/sales_repository.dart';
import 'package:pos_desktop/repositories/activity_repository.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';

class Changed implements IResultSet {
  @override
  BigInt get affectedRows => BigInt.one;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Audit implements ActivityRepository {
  @override
  Future<void> log(
      {int? userId,
      int branchId = 1,
      required String action,
      String? details}) async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class TransferDb implements MySQLService {
  int owner = 4, lotOwner = 4, awardOwner = 4, used = 0;
  double oldSpend = 1000, newSpend = 0;
  bool rolledBack = false, committed = false;
  final writes = <String>[];
  @override
  Future<T> runExclusiveTransaction<T>(Future<T> Function() action) => action();
  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? p]) async {
    if (sql.contains('FROM ${String.fromCharCode(96)}order')) {
      return [
        {
          'customerId': owner,
          'grandTotal': 1000,
          'received': 1000,
          'status': 'COMPLETED'
        }
      ];
    }
    if (sql.contains('FROM customer')) {
      return [
        {'id': 7}
      ];
    }
    if (sql.contains('FROM order_point_usage') ||
        sql.contains('FROM reward_coupon')) {
      return [];
    }
    if (sql.contains('FROM loyalty_order_award')) {
      return [
        {
          'customer_id': awardOwner,
          'point_ledger_id': 3,
          'base_amount': 1000,
          'awarded_points': 25
        }
      ];
    }
    if (sql.contains('FROM point_ledger')) {
      return [
        {'customer_id': lotOwner, 'points_earned': 25, 'points_used': used}
      ];
    }
    throw StateError('Unexpected read: $sql');
  }

  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? p]) async {
    writes.add(sql);
    if (sql == 'ROLLBACK') rolledBack = true;
    if (sql == 'COMMIT') committed = true;
    if (sql.startsWith('UPDATE point_ledger SET customer_id')) {
      lotOwner = p!['cid'] as int;
    }
    if (sql.startsWith('UPDATE loyalty_order_award SET customer_id')) {
      awardOwner = p!['cid'] as int;
    }
    if (sql.startsWith('UPDATE ${String.fromCharCode(96)}order')) {
      owner = p!['cid'] as int;
    }
    if (sql.contains('totalSpending = totalSpending -')) oldSpend -= 1000;
    if (sql.contains('totalSpending = COALESCE(totalSpending, 0) +')) {
      newSpend += 1000;
    }
    return Changed();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test(
      'member correction moves the actual awarded lot and preserves original points',
      () async {
    final db = TransferDb();
    await SalesRepository(dbService: db, activityRepo: Audit())
        .updateOrderCustomer(9, 7);
    expect([db.owner, db.lotOwner, db.awardOwner], [7, 7, 7]);
    expect(db.oldSpend, 0);
    expect(db.newSpend, 1000);
    expect(db.committed, isTrue);
    expect(db.writes.any((s) => s.contains('points_earned =')), isFalse);
  });
  test('already-spent award blocks transfer before changing ownership',
      () async {
    final db = TransferDb()..used = 1;
    await expectLater(
        SalesRepository(dbService: db, activityRepo: Audit())
            .updateOrderCustomer(9, 7),
        throwsStateError);
    expect([db.owner, db.lotOwner, db.awardOwner], [4, 4, 4]);
    expect(db.rolledBack, isTrue);
  });
}
