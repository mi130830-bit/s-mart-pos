import 'dart:io';
import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/services/accounting_export_service.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/services/pdf/substitute_receipt_pdf.dart';

class ExportDb implements MySQLService {
  final calls = <String>[];
  final Map<String, dynamic> parameters = {};
  String? failOn;
  @override
  bool isConnected() => true;
  @override
  Future<List<Map<String, dynamic>>> query(String sql,
      [Map<String, dynamic>? params]) async {
    calls.add(sql);
    parameters.addAll(params ?? {});
    if (failOn != null && sql.contains(failOn!))
      throw StateError('fixture failure');
    if (sql.contains('SHOW TABLES'))
      return [
        {'table': 'order_audit_snapshot'}
      ];
    if (sql.contains('SHOW COLUMNS')) return [];
    if (sql.contains('AS invoiceDate')) {
      return [
        {
          'invoiceDate': '2026-11-01',
          'invoiceNo': 'POS-1',
          'netAmount': '100.00',
          'vatAmount': '7.00',
          'grandTotal': '107.00'
        },
        {
          'invoiceDate': '2026-11-02',
          'invoiceNo': 'POS-2',
          'netAmount': '-10.00',
          'vatAmount': '-0.70',
          'grandTotal': '-10.70'
        },
        {
          'invoiceDate': '2026-11-03',
          'invoiceNo': 'POS-3',
          'netAmount': null,
          'vatAmount': null,
          'grandTotal': '50.00'
        },
      ];
    }
    if (sql.contains('AS poDate'))
      return [
        {'poDate': '2026-11-01', 'internalPoNo': 'PO-1', 'grandTotal': '107.00'}
      ];
    if (sql.contains('AS openingQty'))
      return [
        {
          'productId': 1,
          'openingQty': 10,
          'receivedQty': 5,
          'soldQty': 3,
          'costPerUnit': 2
        }
      ];
    if (sql.contains('SELECT sl.id'))
      return [
        {
          'id': 1,
          'productId': 1,
          'transactionType': 'PURCHASE_IN',
          'quantityChange': 4
        },
        {
          'id': 2,
          'productId': 1,
          'transactionType': 'RETURN_IN',
          'quantityChange': 1
        },
        {
          'id': 3,
          'productId': 1,
          'transactionType': 'ADJUST_FIX',
          'quantityChange': -3
        },
      ];
    if (sql.contains('AS qtyOnHand'))
      return [
        {'qtyOnHand': 12, 'costPerUnit': 2}
      ];
    if (sql.contains('op.id AS paymentId'))
      return [
        {
          'id': 1,
          'grandTotal': 107,
          'changeAmount': 13,
          'paymentId': 1,
          'tenderMethod': 'CASH',
          'amount': 60
        },
        {
          'id': 1,
          'grandTotal': 107,
          'changeAmount': 13,
          'paymentId': 2,
          'tenderMethod': 'TRANSFER',
          'amount': 60
        },
        {
          'id': 2,
          'grandTotal': 100,
          'changeAmount': 0,
          'paymentId': 3,
          'tenderMethod': 'CREDIT',
          'amount': 100
        },
        {
          'id': 3,
          'grandTotal': -10,
          'changeAmount': 0,
          'paymentId': 4,
          'tenderMethod': 'CASH',
          'amount': -10
        },
      ];
    if (sql.contains('AS receivedAmount'))
      return [
        {'id': 9, 'receivedAmount': 20, 'createdAt': '2026-11-02'}
      ];
    if (sql.contains('c.currentDebt AS'))
      return [
        {'totalOutstanding': 500, 'billOutstanding': 300, 'age0to30': 300}
      ];
    if (sql.contains('FROM expense'))
      return [
        {
          'amount': 1234.56,
          'title': 'rent service',
          'expenseDate': '2026-11-01'
        }
      ];
    if (sql.contains('FROM employee_profile'))
      return [
        {
          'empCode': 'EMP1',
          'baseSalary': 20000,
          'prGrossPay': 20000,
          'prSocialSecurity': 0,
          'prNetPay': 20000,
          'status': 'CONFIRMED'
        },
        {'empCode': 'EMP2', 'baseSalary': 20000, 'dailyWage': 500},
      ];
    throw StateError('Unexpected query: $sql');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<List<Data?>> rows(File file) =>
    Excel.decodeBytes(file.readAsBytesSync()).tables.values.first.rows;
List<num> numbers(List<Data?> row) => row
    .map((c) => c?.value)
    .where((v) => v is DoubleCellValue || v is IntCellValue)
    .map((v) => v is DoubleCellValue ? v.value : (v as IntCellValue).value)
    .toList();

// ignore_for_file: curly_braces_in_flow_control_structures

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory output;
  late ExportDb db;
  late AccountingExportService service;
  final start = DateTime(2026, 11, 1);
  final end = DateTime(2026, 11, 30, 23, 59, 59);
  setUp(() async {
    output = await Directory.systemTemp.createTemp('pos_export_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => output.path);
    db = ExportDb();
    service = AccountingExportService(db: db);
  });
  tearDown(() async {
    await output.delete(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
  });
  test(
      'sales retain refunds, legacy totals and POS population without estimating VAT',
      () async {
    final file = await service.buildSalesTaxReportPublic(start, end);
    expect(file, isNotNull);
    expect(numbers(rows(file!)[rows(file).length - 2]).last,
        closeTo(146.3, 0.00001));
    final sql = db.calls.firstWhere((s) => s.contains('AS invoiceDate'));
    expect(sql, contains("('COMPLETED', 'UNPAID', 'PAID')"));
    expect(sql, contains('t.order_id = o.id'));
    expect(sql, isNot(contains('/ 1.07')));
    expect(
        rows(file)
            .expand((r) => r)
            .any((c) => '${c?.value}'.contains('รอตรวจเอกสาร')),
        isTrue);
  });
  test('purchase total is recorded PO amount, not PO plus fabricated VAT',
      () async {
    final file = (await service.buildPurchaseTaxReportPublic(start, end))!;
    expect(numbers(rows(file).last), [107]);
    final sql = db.calls.firstWhere((s) => s.contains('AS poDate'));
    expect(sql, contains("po.status IN ('RECEIVED', 'COMPLETED')"));
    expect(sql, isNot(contains('* 1.07')));
  });
  test(
      'stock detail includes receipts, returns and adjustments with running balance',
      () async {
    final file = (await service.buildStockCardReportPublic(start, end))!;
    final workbook = Excel.decodeBytes(file.readAsBytesSync());
    expect(numbers(workbook.tables['Stock movements']!.rows.last).last, 12);
    expect(db.calls.first, contains('sl3.quantityChange > 0'));
    expect(db.calls.first, contains('sl4.quantityChange < 0'));
    expect(db.calls.first, isNot(contains("transactionType IN")));
  });
  test(
      'receipt total matches POS allocation: mixed tender less change plus debt less refund',
      () async {
    final file =
        (await service.buildSalesPaymentReconReportPublic(start, end))!;
    expect(numbers(rows(file).last), [197, 37, 60, 100, 20, 117]);
  });
  test('AR uses authoritative POS debt and exposes unallocated difference',
      () async {
    final file = (await service.buildArAgingReportPublic(end))!;
    expect(numbers(rows(file).last), [500, 300, 0, 0, 0, 200]);
    expect(db.calls.single, contains('c.currentDebt AS totalOutstanding'));
  });
  test('WHT never infers a tax from expense description', () async {
    final file = (await service.buildWhtSummaryReportPublic(start, end))!;
    expect(numbers(rows(file).last), [1234.56]);
  });
  test(
      'payroll preserves recorded zero contribution and does not invent missing payroll',
      () async {
    final file = (await service.buildPayrollSummaryReportPublic(start, end))!;
    final data = rows(file);
    final employee =
        data.firstWhere((r) => r.any((c) => '${c?.value}' == 'EMP1'));
    expect(numbers([employee[8]]), [0]);
    expect(numbers(data.last).last, 20000);
  });
  test('master archive includes all eight reports and unique export filenames',
      () async {
    final file = (await service.exportMonthlyAccountingPack(start, end))!;
    final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
    expect(archive.files.length, 8);
    final first = (await service.buildEndingInventoryReportPublic(end))!;
    final second = (await service.buildEndingInventoryReportPublic(end))!;
    expect(first.path, isNot(second.path));
  });
  test('master fails visibly and does not create a partial archive', () async {
    db.failOn = 'AS poDate';
    expect(await service.exportMonthlyAccountingPack(start, end), isNull);
    expect(service.lastError, contains('02_VAT_Purchase'));
    expect(
        output
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.zip')),
        isEmpty);
  });
  test('invalid substitute receipt is rejected before generation', () async {
    expect(
        SubstituteReceiptPdfGenerator().generate(
            documentNo: 'T',
            date: start,
            claimantName: '',
            claimantPosition: '',
            items: []),
        throwsArgumentError);
  });
  test('substitute receipt supports many rows over multiple pages', () async {
    final bytes = await SubstituteReceiptPdfGenerator().generate(
        documentNo: 'TEST',
        date: start,
        claimantName: 'Test',
        claimantPosition: 'Staff',
        items: List.generate(
            50,
            (i) => SubstituteReceiptItem(
                date: start,
                description: 'Expense $i',
                amount: 10,
                reasonNoReceipt: 'No receipt')));
    expect(bytes.length, greaterThan(1000));
  });
}
