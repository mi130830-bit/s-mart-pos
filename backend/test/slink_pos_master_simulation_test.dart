import 'dart:async';
import 'dart:convert';
import 'package:backend/controllers/debt_controller.dart';
import 'package:backend/controllers/job_controller.dart';
import 'package:backend/controllers/order_controller.dart';
import 'package:backend/db_config.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class _SimRow implements ResultSetRow {
  _SimRow(this._data);
  final Map<String, dynamic> _data;

  @override
  Map<String, String?> assoc() =>
      _data.map((k, v) => MapEntry(k, v?.toString()));

  @override
  String? colAt(int col) =>
      col >= 0 && col < _data.length ? _data.values.elementAt(col)?.toString() : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SimResult implements IResultSet {
  _SimResult(this._dataRows, {int lastInsertId = 0, int affected = 1})
      : _lastInsertId = BigInt.from(lastInsertId),
        _affected = BigInt.from(affected);

  final List<Map<String, dynamic>> _dataRows;
  final BigInt _lastInsertId;
  final BigInt _affected;

  @override
  BigInt get lastInsertID => _lastInsertId;
  @override
  BigInt get affectedRows => _affected;
  @override
  int get numOfRows => _dataRows.length;
  @override
  Iterable<ResultSetRow> get rows => _dataRows.map(_SimRow.new).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _QueryResponder = _SimResult Function(
  String sql,
  Map<String, dynamic>? params,
);

class _SimConnection implements MySQLConnection {
  _SimConnection(this.responder);
  final _QueryResponder responder;
  final executed = <({String sql, Map<String, dynamic>? params})>[];

  @override
  bool get connected => true;

  @override
  Future<IResultSet> execute(
    String query, [
    Map<String, dynamic>? params,
    bool iterable = false,
  ]) async {
    executed.add((sql: query.trim(), params: params));
    return responder(query.trim(), params);
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FutureOr<Response> _runScoped(
  Handler handler,
  Request request,
  _SimConnection db,
) {
  return DbConfig.requestScope(connect: () async => db)(handler)(request);
}

void main() {
  group('POS-Master End-to-End Backend Simulations', () {
    test(
      'JobController: active jobs use dj.jobType and pickup skips delivery_history',
      () async {
        final db = _SimConnection((sql, params) {
          if (sql.contains('FROM delivery_jobs dj')) {
            return _SimResult([
              {
                'orderId': 501,
                'firebaseJobId': 'fb_501',
                'status': 'PENDING',
                'jobCreatedAt': '2026-12-07 10:00:00',
                'grandTotal': '1250.00',
                'received': '500.00',
                'changeAmount': '50.00',
                'note': 'ลูกค้าเข้าไปรับหน้าลาน',
                'deliveryType': 'delivery',
                'jobType': 'pickup',
                'paymentMethod': 'CREDIT',
                'customerId': 88,
                'customerName': 'สมชาย ใจดี',
                'customerPhone': '0812345678',
                'customerAddress': 'ท่าข้าม',
                'customerGps': '16.1601,100.8023',
                'customerDistKm': '2.5',
              },
            ]);
          }
          if (sql.contains('FROM orderitem oi')) {
            return _SimResult([
              {'orderId': 501, 'name': 'ปูนตราเสือ', 'qty': 5, 'price': 160, 'total': 800},
            ]);
          }
          return _SimResult([]);
        });

        final activeResp = await _runScoped(
          JobController().router.call,
          Request('GET', Uri.parse('http://local/active')),
          db,
        );
        expect(activeResp.statusCode, 200);
        final activeJson = jsonDecode(await activeResp.readAsString());
        final job = activeJson['data'][0];
        expect(job['jobType'], 'pickup');
        expect(job['totalAmount'], '800.00'); // 1250 - (500 - 50)
        expect(job['customer']['name'], 'สมชาย ใจดี');
        expect(job['customer']['lat'], '16.1601');

        final completeResp = await _runScoped(
          JobController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/complete'),
            body: jsonEncode({
              'orderId': 501,
              'jobType': 'customer_pickup',
              'customerName': 'สมชาย ใจดี',
            }),
          ),
          db,
        );
        expect(completeResp.statusCode, 200);
        final completeJson = jsonDecode(await completeResp.readAsString());
        expect(completeJson['skippedHistory'], isTrue);
        expect(
          db.executed.any((q) => q.sql.contains('INSERT INTO delivery_history')),
          isFalse,
        );
        expect(
          db.executed.any(
            (q) => q.sql.contains("UPDATE delivery_jobs SET status = 'COMPLETED'"),
          ),
          isTrue,
        );
      },
    );

    test(
      'DebtController: canonical TRANSFER/MIXED receipts and 409 alreadySettled guard',
      () async {
        // Case 1: Pure QR normalizes to TRANSFER in debt_payment_receipt
        final qrDb = _SimConnection((sql, params) {
          if (sql.contains('FROM customer WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'currentDebt': '1000.00'}]);
          }
          if (sql.contains('FROM `order` WHERE id = :id')) {
            return _SimResult([
              {'grandTotal': '1000.00', 'received': '0.00', 'status': 'UNPAID'},
            ]);
          }
          if (sql.contains('FROM debt_payment_receipt WHERE receiptNo LIKE')) {
            return _SimResult([{'maxSeq': 3}]);
          }
          if (sql.contains('INSERT INTO debt_payment_receipt')) {
            return _SimResult([], lastInsertId: 77);
          }
          return _SimResult([]);
        });

        final qrResp = await _runScoped(
          DebtController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/cod-payment'),
            body: jsonEncode({
              'customerId': 12,
              'orderId': 300,
              'amount': 1000.0,
              'paymentMethod': 'QR',
              'jobId': 'job_qr_1',
            }),
          ),
          qrDb,
        );
        expect(qrResp.statusCode, 200);
        final receiptInsert = qrDb.executed.firstWhere(
          (q) => q.sql.contains('INSERT INTO debt_payment_receipt'),
        );
        expect(receiptInsert.params?['pm'], 'TRANSFER');
        expect(receiptInsert.params?['cash'], 0.0);
        expect(receiptInsert.params?['xfer'], 1000.0);
        expect(receiptInsert.params?['note']?.toString(), contains('(QR)'));

        // Case 2: Split payment sends cash + transfer -> MIXED
        final mixedDb = _SimConnection((sql, params) {
          if (sql.contains('FROM customer WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'currentDebt': '1000.00'}]);
          }
          if (sql.contains('FROM `order` WHERE id = :id')) {
            return _SimResult([
              {'grandTotal': '1000.00', 'received': '0.00', 'status': 'UNPAID'},
            ]);
          }
          if (sql.contains('FROM debt_payment_receipt WHERE receiptNo LIKE')) {
            return _SimResult([{'maxSeq': 4}]);
          }
          if (sql.contains('INSERT INTO debt_payment_receipt')) {
            return _SimResult([], lastInsertId: 78);
          }
          return _SimResult([]);
        });
        final mixedResp = await _runScoped(
          DebtController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/cod-payment'),
            body: jsonEncode({
              'customerId': 12,
              'orderId': 301,
              'amount': 1000.0,
              'transferAmount': 650.0,
              'paymentMethod': 'MIXED',
              'jobId': 'job_mix_1',
            }),
          ),
          mixedDb,
        );
        expect(mixedResp.statusCode, 200);
        final mixedInsert = mixedDb.executed.firstWhere(
          (q) => q.sql.contains('INSERT INTO debt_payment_receipt'),
        );
        expect(mixedInsert.params?['pm'], 'MIXED');
        expect(mixedInsert.params?['cash'], 350.0);
        expect(mixedInsert.params?['xfer'], 650.0);

        // Case 3: COD exceeds customer totalDebt (>0) -> 409 alreadySettled: false;
        // exceeds single order outstanding -> 400 alreadySettled: false
        final overpayCustDb = _SimConnection((sql, params) {
          if (sql.contains('FROM customer WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'currentDebt': '200.00'}]);
          }
          return _SimResult([]);
        });
        final overpayCustResp = await _runScoped(
          DebtController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/cod-payment'),
            body: jsonEncode({
              'customerId': 12,
              'orderId': 302,
              'amount': 500.0,
              'jobId': 'job_over_cust',
            }),
          ),
          overpayCustDb,
        );
        expect(overpayCustResp.statusCode, 409);
        expect(
          jsonDecode(await overpayCustResp.readAsString())['alreadySettled'],
          isFalse,
        );

        final overpayOrderDb = _SimConnection((sql, params) {
          if (sql.contains('FROM customer WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'currentDebt': '500.00'}]);
          }
          if (sql.contains('FROM `order` WHERE id = :id')) {
            return _SimResult([
              {'grandTotal': '500.00', 'received': '200.00', 'status': 'UNPAID'},
            ]);
          }
          return _SimResult([]);
        });
        final overpayResp = await _runScoped(
          DebtController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/cod-payment'),
            body: jsonEncode({
              'customerId': 12,
              'orderId': 302,
              'amount': 500.0,
              'jobId': 'job_over_order',
            }),
          ),
          overpayOrderDb,
        );
        expect(overpayResp.statusCode, 400);
        final overpayJson = jsonDecode(await overpayResp.readAsString());
        expect(overpayJson['alreadySettled'], isFalse);
      },
    );

    test(
      'OrderController: COMPANY linked stock deduction + LoyaltyAwardService + CREDIT guard',
      () async {
        // Paid CASH member order with COMPANY parent product linked to child
        final paidDb = _SimConnection((sql, params) {
          if (sql.contains('COALESCE(owner_type')) {
            return _SimResult([
              {
                'id': 10,
                'name': 'แพ็คสกรู',
                'retailPrice': '250.00',
                'costPrice': '180.00',
                'owner_type': 'COMPANY',
                'trackStock': '1',
              },
            ]);
          }
          if (sql.contains('INSERT INTO `order`')) {
            return _SimResult([], lastInsertId: 901);
          }
          if (sql.contains('SELECT id, name FROM product WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'id': 10, 'name': 'แพ็คสกรู'}]);
          }
          if (sql.contains('WHERE pc.parent_product_id = :pid')) {
            return _SimResult([
              {'child_product_id': 11, 'ratio': '10', 'child_name': 'สกรูตัวเดียว'},
            ]);
          }
          if (sql.contains('FROM `order` o') && sql.contains('loyalty_order_award')) {
            return _SimResult([]); // Checked inside LoyaltyAwardService lock query
          }
          if (sql.contains('FROM `order` o') && sql.contains('JOIN customer c')) {
            return _SimResult([
              {
                'id': 901,
                'customerId': 55,
                'grandTotal': '500.00',
                'received': '500.00',
                'status': 'COMPLETED',
                'dateOfBirth': '1990-01-01',
                'permanentMultiplier': '1',
                'loyaltySegment': 'CUSTOMER',
              },
            ]);
          }
          if (sql.contains('FROM loyalty_order_award')) return _SimResult([]);
          if (sql.contains('FROM loyalty_payment_event')) return _SimResult([]);
          if (sql.contains('FROM system_settings')) {
            return _SimResult([
              {'setting_key': 'point_enabled', 'setting_value': 'false'},
            ]);
          }
          return _SimResult([]);
        });

        final paidResp = await _runScoped(
          OrderController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/'),
            context: {'user': {'id': 9, 'role': 'CASHIER'}},
            body: jsonEncode({
              'customerId': 55,
              'paymentMethod': 'CASH',
              'deliveryType': 'delivery',
              'items': [
                {'productId': 10, 'quantity': 2},
              ],
            }),
          ),
          paidDb,
        );
        expect(paidResp.statusCode, 200);
        // Verify child product #11 deducted via LinkedStockService (2 * 10 = 20)
        expect(
          paidDb.executed.any(
            (q) =>
                q.sql.contains('UPDATE product SET stockQuantity = stockQuantity - :qty') &&
                q.params?['id'] == 11 &&
                q.params?['qty'] == 20.0,
          ),
          isTrue,
        );
        // Verify company_stock_qty updated & stockledger stamped COMPANY
        expect(
          paidDb.executed.any(
            (q) => q.sql.contains('company_stock_qty = GREATEST'),
          ),
          isTrue,
        );
        expect(
          paidDb.executed.any(
            (q) =>
                q.sql.contains('UPDATE stockledger SET owner_type = :ownerType') &&
                q.params?['ownerType'] == 'COMPANY',
          ),
          isTrue,
        );
        // Verify delivery_jobs inserted for deliveryType == 'delivery'
        expect(
          paidDb.executed.any((q) => q.sql.contains('INSERT INTO delivery_jobs')),
          isTrue,
        );
        // Verify LoyaltyAwardService locked order before COMMIT
        expect(
          paidDb.executed.any((q) => q.sql.contains('FROM loyalty_order_award')),
          isTrue,
        );

        // Credit order skips order_payment and loyalty award
        final creditDb = _SimConnection((sql, params) {
          if (sql.contains('COALESCE(owner_type')) {
            return _SimResult([
              {
                'id': 10,
                'name': 'แพ็คสกรู',
                'retailPrice': '250.00',
                'costPrice': '180.00',
                'owner_type': 'PERSONAL_OLD',
                'trackStock': '0',
              },
            ]);
          }
          if (sql.contains('INSERT INTO `order`')) {
            return _SimResult([], lastInsertId: 902);
          }
          if (sql.contains('FROM customer WHERE id = :id FOR UPDATE')) {
            return _SimResult([{'currentDebt': '100.00'}]);
          }
          return _SimResult([]);
        });

        final creditResp = await _runScoped(
          OrderController().router.call,
          Request(
            'POST',
            Uri.parse('http://local/'),
            context: {'user': {'id': 9, 'role': 'CASHIER'}},
            body: jsonEncode({
              'customerId': 55,
              'paymentMethod': 'CREDIT',
              'items': [
                {'productId': 10, 'quantity': 2},
              ],
            }),
          ),
          creditDb,
        );
        expect(creditResp.statusCode, 200);
        expect(
          creditDb.executed.any((q) => q.sql.contains('INSERT INTO order_payment')),
          isFalse,
        );
        expect(
          creditDb.executed.any(
            (q) =>
                q.sql.contains('INSERT INTO debtor_transaction') &&
                q.params?['bAfter'] == 600.0,
          ),
          isTrue,
        );
      },
    );
  });
}
