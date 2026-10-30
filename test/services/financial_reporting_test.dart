import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/repositories/sales_repository.dart';
import 'package:pos_desktop/services/sales/payment_totals_service.dart';
import 'package:pos_desktop/models/payment_record.dart';

class ReportDb implements MySQLService {
  final queries = <String>[];
  bool missingCost = false;
  bool fail = false;
  @override
  bool isConnected() => true;
  @override
  Future<List<Map<String, dynamic>>> query(String sql, [Map<String, dynamic>? params]) async {
    queries.add(sql);
    if (fail) throw StateError('offline');
    if (sql.startsWith('SHOW TABLES')) return [];
    if (sql.contains('AS totalSales')) return [{'label': '2026-10-30', 'totalSales': 900, 'orderCount': 2}];
    if (sql.contains('AS missingCostCount')) return [{'label': '2026-10-30', 'totalCost': 630, 'missingCostCount': missingCost ? 1 : 0}];
    if (sql.contains('op.paymentMethod AS tenderMethod')) { return [
      {'id': 1, 'grandTotal': 1000, 'changeAmount': 100, 'paymentId': 1, 'tenderMethod': 'cash', 'amount': 400},
      {'id': 1, 'grandTotal': 1000, 'changeAmount': 100, 'paymentId': 2, 'tenderMethod': 'credit', 'amount': 700},
      {'id': 2, 'grandTotal': -100, 'changeAmount': 0, 'paymentId': 3, 'tenderMethod': 'cash', 'amount': -100},
    ]; }
    if (sql.contains('SUM(-amount)')) return [{'total': 200}];
    return [];
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final start = DateTime(2026, 10, 30);
  final end = DateTime(2026, 10, 30, 23, 59, 59);
  test('mixed credit, change, cash refund and debt receipt are separate from sales', () async {
    final db = ReportDb();
    final repo = SalesRepository(dbService: db);
    expect(await repo.getCashReceiptsByDateRange(start, end), 400);
    final sales = await repo.getSalesStatsByDateRange(start, end, 'DAILY');
    expect(sales.single['totalSales'], 900);
    expect(sales.single['totalCost'], 630);
    expect(sales.single['orderCount'], 2);
  });
  test('missing historical costs suppress profit instead of using current costs', () async {
    final repo = SalesRepository(dbService: ReportDb()..missingCost = true);
    final rows = await repo.getSalesStatsByDateRange(start, end, 'DAILY');
    expect((rows.single['totalCost'] as double).isNaN, true);
  });
  test('database failure must not masquerade as zero sales', () async {
    final repo = SalesRepository(dbService: ReportDb()..fail = true);
    await expectLater(repo.getSalesStatsByDateRange(start, end, 'DAILY'), throwsStateError);
  });
  test('history does not silently truncate at 500 rows', () async {
    final db = ReportDb();
    await SalesRepository(dbService: db).getOrdersByDateRange(start, end);
    expect(db.queries.last, isNot(contains('LIMIT 500')));
  });
  test('PromptPay is a bank receipt and change is subtracted once', () {
    expect(PaymentTotalsService.method('PROMPTPAY'), 'TRANSFER');
    expect(PaymentTotalsService.netPayments([
      PaymentRecord(method: 'cash', amount: 700),
      PaymentRecord(method: 'cash', amount: 500),
    ], 200, 1000), {'CASH': 1000});
  });
}
