import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:decimal/decimal.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:pos_desktop/models/order_item.dart';
import 'package:pos_desktop/models/customer.dart';
import 'package:pos_desktop/models/payment_record.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/services/settings_service.dart';
import 'package:pos_desktop/services/notification_service.dart';
import 'package:pos_desktop/services/sales/order_processing_service.dart';
import 'package:pos_desktop/services/sales/price_calculation_service.dart';
import 'package:pos_desktop/services/sales/payment_totals_service.dart';
import 'package:pos_desktop/repositories/stock_repository.dart';
import 'package:pos_desktop/repositories/customer_repository.dart';
import 'package:pos_desktop/repositories/debtor_repository.dart';
import 'package:pos_desktop/repositories/sales_repository.dart';
import 'package:pos_desktop/repositories/activity_repository.dart';
import 'package:pos_desktop/repositories/shift_repository.dart';
import 'package:pos_desktop/screens/pos/payment_modal/dialogs/return_credit_dialog.dart';

class Result implements IResultSet {
  @override
  BigInt get lastInsertID => BigInt.from(99);
  @override
  BigInt get affectedRows => BigInt.one;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class MemoryDB implements MySQLService {
  final writes = <(String, Map<String, dynamic>)>[];
  double debt = 1000;
  bool failPayment = false;
  bool invalidReference = false;
  bool committed = false;
  String? payload;
  @override
  bool isConnected() => true;
  @override
  Future<T> runExclusiveTransaction<T>(Future<T> Function() action) => action();
  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? p]) async {
    writes.add((sql, p ?? {}));
    if (sql.contains('INSERT INTO `order`')) {
      payload = p!['payloadHash'] as String;
    }
    if (sql == 'COMMIT;') committed = true;
    if (failPayment && sql.contains('INSERT INTO order_payment')) {
      throw StateError('Injected failure');
    }
    if (sql.contains('SET currentDebt = :bal')) debt = p!['bal'] as double;
    return Result();
  }

  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? p]) async {
    if (sql.contains('idempotencyPayloadHash')) {
      return committed
          ? [
              {'id': 99, 'idempotencyPayloadHash': payload}
            ]
          : [];
    }
    if (sql.startsWith('SHOW COLUMNS')) {
      return [
        {'Field': 'exists'}
      ];
    }
    if (sql.contains('SELECT currentDebt')) {
      return [
        {'currentDebt': debt}
      ];
    }
    if (sql.contains('SELECT id FROM customer')) {
      return [
        {'id': 1}
      ];
    }
    if (sql.contains('AS loyaltySegment')) {
      return [
        {'id': 1, 'loyaltySegment': 'CUSTOMER'}
      ];
    }
    if (sql.contains('SELECT id FROM `order`')) {
      return invalidReference
          ? []
          : [
              {'id': 10}
            ];
    }
    if (sql.contains('SELECT id, orderNumber')) {
      return [
        {
          'id': 10,
          'orderNumber': '10',
          'createdAt': '2026-10-01',
          'grandTotal': 1000,
          'received': 0
        }
      ];
    }
    if (sql.contains('SELECT productName')) {
      return [
        {'productName': 'Fixture', 'quantity': 1, 'total': 1000}
      ];
    }
    if (sql
        .contains("dt.transactionType IN ('CREDIT_SALE', 'RETURN_CREDIT')")) {
      return [
        {
          'orderId': 10,
          'amount': 1000,
          'grandTotal': 1000,
          'received': 0,
          'createdAt': '2026-10-01 10:00:00',
          'transactionType': 'CREDIT_SALE'
        },
        {
          'orderId': 99,
          'amount': -200,
          'grandTotal': -200,
          'received': 0,
          'createdAt': '2026-10-12 10:00:00',
          'transactionType': 'RETURN_CREDIT'
        },
      ];
    }
    return [];
  }

  Map<String, dynamic> get header =>
      writes.firstWhere((w) => w.$1.contains('INSERT INTO `order`')).$2;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected DB call: ${i.memberName}');
}

class Stock implements StockRepository {
  final changes = <double>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #adjustStock) {
      changes.add(i.namedArguments[#quantityChange] as double);
      return Future<bool>.value(true);
    }
    return super.noSuchMethod(i);
  }
}

class Notices implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class Settings implements SettingsService {
  @override
  double get pointPriceRate => 100;
  @override
  bool get pointEnabled => false;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected settings call');
}

class Customers implements CustomerRepository {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected customer call');
}

OrderItem item(double amount) => OrderItem(
    productId: 1,
    productName: 'Fixture',
    price: Decimal.parse(amount.abs().toString()),
    quantity: Decimal.fromInt(amount < 0 ? -1 : 1),
    total: Decimal.parse(amount.toString()),
    discount: Decimal.zero);
final customer =
    Customer(id: 1, memberCode: 'TEST', currentPoints: 0, firstName: 'Fixture');
OrderProcessingService service(MemoryDB db, Stock stock) =>
    OrderProcessingService(
        dbService: db,
        stockRepo: stock,
        debtorRepo: DebtorRepository(dbService: db),
        customerRepo: Customers(),
        notificationService: Notices(),
        settings: Settings());
Future<int> refund(MemoryDB db, {int? reference = 10, double amount = -200}) =>
    service(db, Stock()).processOrder(
        cart: [item(amount)],
        currentCustomer: customer,
        payments: [PaymentRecord(method: 'credit', amount: amount)],
        total: amount,
        discountAmount: 0,
        grandTotal: amount,
        returnReferenceOrderId: reference);

class NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('Network forbidden in tests');
}

class Activity implements ActivityRepository {
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class LifecycleDB extends MemoryDB {
  String status = 'COMPLETED';
  double stockUndo = 0;
  bool sourceHasReturns = false;
  bool linkedReturn = false;
  String originalStatus = 'COMPLETED';
  double returnedAlready = 0;
  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? p]) async {
    if (sql.contains('SELECT r.id FROM orderitem')) return sourceHasReturns ? [{'id': 999}] : [];
    if (sql.contains('SELECT id, orderId, productId, quantity, total')) {
      return [{'id': 101, 'orderId': 10, 'productId': 1, 'quantity': 2, 'total': 200, 'conversionFactor': 12}];
    }
    if (sql.contains('SELECT id, status FROM `order`')) return [{'id': 10, 'status': originalStatus}];
    if (sql.contains('SELECT oi.quantity, oi.total')) return [{'quantity': -returnedAlready, 'total': -100 * returnedAlready}];
    if (sql.contains('original_order_item_id IS NOT NULL')) {
      return linkedReturn ? [{'productId': 1, 'productName': 'Return', 'price': 100,
        'quantity': -2, 'total': -200, 'discount': 0, 'conversionFactor': 12,
        'original_order_item_id': 101, 'original_order_id': 10}] : [];
    }
    if (sql.contains('SELECT * FROM `order`') ||
        sql.contains('SELECT status, received, grandTotal')) {
      return [
        {
          'id': 99,
          'status': status,
          'received': -200,
          'grandTotal': -200,
          'customerId': null
        }
      ];
    }
    if (sql.contains('SELECT id, customerId FROM `order`')) {
      return [
        {'id': 99, 'customerId': null}
      ];
    }
    if (sql.contains('SELECT * FROM orderitem')) {
      return [
        {'productId': 1, 'quantity': -2, 'conversionFactor': 12},
        {'productId': 2, 'quantity': 1, 'conversionFactor': 6}
      ];
    }
    if (sql.contains('SUM(quantityChange) AS quantity')) {
      return stockUndo == 0
          ? []
          : [
              {'productId': 1, 'quantity': stockUndo}
            ];
    }
    if (sql.contains('UPDATE `order` SET status = :status')) {
      status = p!['status'] as String;
      return [];
    }
    return super.query(sql, p);
  }

  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? p]) async {
    if (sql.contains("SET status = 'VOID'")) status = 'VOID';
    if (sql.contains("'UNVOID_OUT'")) stockUndo += p!['qty'] as double;
    return super.execute(sql, p);
  }
}

class ReportingDB extends MemoryDB {
  final rows = <Map<String, dynamic>>[];
  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? p]) async {
    if (sql.contains('LEFT JOIN order_payment')) return rows;
    return super.query(sql, p);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HttpOverrides.global = NoNetwork());
  tearDown(() => HttpOverrides.global = null);
  test('Source bill with active linked returns cannot be voided', () async {
    final db = LifecycleDB()..sourceHasReturns = true;
    final stock = Stock();
    final repo = SalesRepository(dbService: db, activityRepo: Activity(), stockRepo: stock);
    await expectLater(repo.voidOrder(99), throwsStateError);
    expect(db.status, 'COMPLETED'); expect(stock.changes, isEmpty);
    expect(db.writes.any((w) => w.$1 == 'ROLLBACK;'), true);
  });
  for (final invalidSource in [false, true]) {
    test('Unvoid rechecks ${invalidSource ? 'original status' : 'used quota'} before restoring anything', () async {
      final db = LifecycleDB()..status = 'VOID'..linkedReturn = true
        ..returnedAlready = invalidSource ? 0 : 1
        ..originalStatus = invalidSource ? 'VOID' : 'COMPLETED';
      final repo = SalesRepository(dbService: db, activityRepo: Activity(), stockRepo: Stock());
      await expectLater(repo.unvoidOrder(99, 'test'), throwsStateError);
      expect(db.status, 'VOID'); expect(db.committed, false);
      expect(db.writes.any((w) => w.$1.startsWith('UPDATE product')), false);
    });
  }
  test('Unvoid linked return succeeds when original quota remains available', () async {
    final db = LifecycleDB()..status = 'VOID'..linkedReturn = true..stockUndo = -24;
    final repo = SalesRepository(dbService: db, activityRepo: Activity(), stockRepo: Stock());
    await repo.unvoidOrder(99, 'test');
    expect(db.status, 'COMPLETED'); expect(db.committed, true);
  });
  test('Void reverses both signs and stored conversion factors once', () async {
    final db = LifecycleDB();
    final stock = Stock();
    final repo = SalesRepository(
        dbService: db, activityRepo: Activity(), stockRepo: stock);
    await repo.voidOrder(99);
    await repo.voidOrder(99);
    expect(stock.changes, [-24, 6]);
    expect(db.status, 'VOID');
  });
  test('Unvoid restores actual reversed ledger and skips repeat', () async {
    final db = LifecycleDB()
      ..status = 'VOID'
      ..stockUndo = -24;
    final repo = SalesRepository(
        dbService: db, activityRepo: Activity(), stockRepo: Stock());
    await repo.unvoidOrder(99, 'test');
    await repo.unvoidOrder(99, 'test');
    final moves =
        db.writes.where((w) => w.$1.startsWith('UPDATE product')).toList();
    expect(moves.length, 1);
    expect(moves.single.$2['qty'], 24);
    expect(db.stockUndo, 0);
    expect(db.status, 'COMPLETED');
    expect(db.writes.any((w) => w.$1.contains('loyalty_order_award')), false);
  });
  test('Unvoid without prior stock reversal does not change stock', () async {
    final db = LifecycleDB()..status = 'VOID';
    await SalesRepository(
            dbService: db, activityRepo: Activity(), stockRepo: Stock())
        .unvoidOrder(99, 'test');
    expect(db.writes.any((w) => w.$1.startsWith('UPDATE product')), false);
  });
  test(
      'Shift and payment statistics share net totals; legacy single method supported',
      () async {
    final db = ReportingDB();
    for (final tender in <(String, double)>[
      ('cash', 200),
      ('CASH', 300),
      ('qr', 200)
    ]) {
      db.rows.add({
        'id': 1,
        'grandTotal': 500,
        'received': 700,
        'changeAmount': 200,
        'paymentMethod': 'cash,qr',
        'paymentId': db.rows.length + 1,
        'tenderMethod': tender.$1,
        'amount': tender.$2
      });
    }
    db.rows.add({
      'id': 2,
      'grandTotal': -100,
      'received': -100,
      'changeAmount': 0,
      'paymentMethod': 'qr',
      'paymentId': 4,
      'tenderMethod': 'qr',
      'amount': -100
    });
    db.rows.add({
      'id': 3,
      'grandTotal': 50,
      'received': 100,
      'changeAmount': 50,
      'paymentMethod': 'CASH',
      'paymentId': null
    });
    final shift = await ShiftRepository(db: db).getShiftTotals(DateTime(2026));
    expect(shift['totalCash'], 350);
    expect(shift['totalTransfer'], 100);
    expect(shift['totalSales'], 450);
    final stats = await SalesRepository(dbService: db)
        .getPaymentMethodStats(DateTime(2026), DateTime(2027));
    expect(stats.firstWhere((r) => r['method'] == 'CASH')['total'], 350);
    expect(stats.firstWhere((r) => r['method'] == 'TRANSFER')['total'], 100);
  });
  for (final scenario in <(String, List<double>, double)>[
    ('return only', [-500], -500),
    ('refund difference', [-500, 300], -200),
    ('collect difference', [-500, 800], 300),
    ('equal exchange', [-500, 500], 0),
  ]) {
    test('Calculation and persisted cash: ${scenario.$1}', () async {
      final cart = scenario.$2.map(item).toList();
      final total = PriceCalculationService()
          .calculateTotals(
              cart: cart,
              billDiscountVal: 0,
              isPercentDiscount: false,
              promoDiscountVal: 0,
              vatType: VatType.none)
          .grandTotal
          .toDouble();
      expect(total, scenario.$3);
      final db = MemoryDB();
      final stock = Stock();
      final svc = service(db, stock);
      Future<int> save() => svc.processOrder(
          idempotencyKey: 'same-checkout',
          cart: cart,
          currentCustomer: null,
          payments: [PaymentRecord(method: 'CASH', amount: total)],
          total: total,
          discountAmount: 0,
          grandTotal: total);
      await save();
      await save();
      expect(db.header['grand'], total);
      expect(db.header['rcv'], total);
      expect(db.header['chg'], 0);
      expect(db.header['status'], 'COMPLETED');
      expect(
          stock.changes, scenario.$2.map((a) => a < 0 ? 1.0 : -1.0).toList());
    });
  }
  test(
      'Credit return has reference, zero change and separate negative pending bill',
      () async {
    final db = MemoryDB();
    await refund(db);
    expect(db.debt, 800);
    expect(db.header['chg'], 0);
    expect(db.header['rcv'], 0);
    expect(db.header['note'], contains('#10'));
    final bills = await DebtorRepository(dbService: db).getPendingBills(1);
    expect(bills.map((b) => b.remaining), [1000, -200]);
    expect(bills.fold<double>(0, (sum, b) => sum + b.remaining), db.debt);
    expect(db.writes.any((w) => w.$1.contains('UPDATE `order` SET received')),
        false);
  });
  test('Credit return blocks excess based on locked current debt', () async {
    final db = MemoryDB()..debt = 100;
    await expectLater(refund(db), throwsStateError);
    expect(db.committed, false);
    expect(db.writes.any((w) => w.$1.contains('INSERT INTO `order`')), false);
  });
  test('Credit return requires a reference', () async {
    await expectLater(refund(MemoryDB(), reference: null), throwsStateError);
  });
  test('Credit return rejects invalid reference customer or void bill',
      () async {
    await expectLater(
        refund(MemoryDB()..invalidReference = true), throwsStateError);
  });
  test('Transfer return persists QR and negative received', () async {
    final db = MemoryDB();
    await service(db, Stock()).processOrder(
        cart: [item(-200)],
        currentCustomer: null,
        payments: [PaymentRecord(method: 'qr', amount: -200)],
        total: -200,
        discountAmount: 0,
        grandTotal: -200);
    expect(db.header['pm'], 'qr');
    expect(db.header['rcv'], -200);
    expect(db.header['chg'], 0);
  });
  test('Payment insert failure requests rollback and never commits', () async {
    final db = MemoryDB()..failPayment = true;
    await expectLater(refund(db), throwsStateError);
    expect(db.writes.any((w) => w.$1 == 'ROLLBACK;'), true);
    expect(db.committed, false);
  });
  test('Mixed payment splits cash and transfer', () {
    expect(
        PaymentTotalsService.netPayments([
          PaymentRecord(method: 'cash', amount: 100),
          PaymentRecord(method: 'qr', amount: 200)
        ], 0, 300),
        {'CASH': 100, 'TRANSFER': 200});
  });
  test('Multiple cash tenders subtract change only once', () {
    expect(
        PaymentTotalsService.netPayments([
          PaymentRecord(method: 'cash', amount: 200),
          PaymentRecord(method: 'CASH', amount: 300)
        ], 200, 300),
        {'CASH': 300});
  });
  test('Credit refund never creates phantom cash change', () {
    expect(PaymentTotalsService.change(-200, 0), 0);
    expect(
        PaymentTotalsService.netPayments(
            [PaymentRecord(method: 'credit', amount: -200)], 200, -200),
        {'CREDIT': -200});
  });
  for (final width in [400.0, 1000.0]) {
    testWidgets('Return dialog selects reference and fits $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ReturnCreditDialog(
                  customerId: 1, refund: 200, db: MemoryDB()))));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'ยืนยันลดหนี้'))
              .onPressed,
          isNull);
      await tester.tap(find.text('บิล 10'));
      await tester.pump();
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'ยืนยันลดหนี้'))
              .onPressed,
          isNotNull);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Return dialog blocks excess debt', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ReturnCreditDialog(
                customerId: 1, refund: 500, db: MemoryDB()..debt = 300))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('บิล 10'));
    await tester.pump();
    expect(find.textContaining('ยอดคืนเกินหนี้'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'ยืนยันลดหนี้'))
            .onPressed,
        isNull);
  });
}
