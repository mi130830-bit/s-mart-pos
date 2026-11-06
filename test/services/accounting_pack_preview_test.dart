import 'dart:io';
import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pos_desktop/services/accounting_export_service.dart';
import 'package:pos_desktop/services/accounting_plan_reference.dart';
import 'package:pos_desktop/services/pdf/accounting_pack_pdf.dart';
import 'package:pos_desktop/screens/reports/tax_document_hub_screen.dart'
    show TaxExpenseItem;
import 'accounting_export_service_test.dart' show ExportDb;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory output;
  late AccountingExportService service;
  final start = DateTime(2026, 11, 1);
  final end = DateTime(2026, 11, 30, 23, 59, 59);
  setUp(() async {
    output = await Directory.systemTemp.createTemp('accounting_preview_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => output.path);
    service = AccountingExportService(db: ExportDb());
  });
  tearDown(() async {
    await output.delete(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
  });
  test(
      'preview ZIP contains PDF and all nine workbooks without changing plan amounts',
      () async {
    final plan = accountingPlanReference2026();
    expect(
        plan.fold<double>(0, (s, r) => s + (r['grossAmount'] as num)), 187500);
    final zip = await service.exportMonthlyAccountingPack(start, end,
        includePreview: true, expensePlan: plan);
    expect(zip, isNotNull, reason: service.lastError);
    final archive = ZipDecoder().decodeBytes(await zip!.readAsBytes());
    expect(archive.files.length, 11);
    final pdf = archive.files.singleWhere((f) => f.name.endsWith('.pdf'));
    expect(pdf.content, await File(service.lastPreviewPath!).readAsBytes());
    final planBook = Excel.decodeBytes(
        archive.files.singleWhere((f) => f.name.startsWith('09_')).content);
    final rows = planBook.tables['แผนค่าใช้จ่ายแยกจากยอดจริง']!.rows;
    expect('${rows.last[10]!.value}', anyOf('187500', '187500.0'));
    final salary = rows
        .firstWhere((r) => r.length > 3 && '${r[1]?.value}' == 'slides_2026_4');
    expect('${salary[12]?.value}', 'รอคำนวณ');
    expect(planBook.tables.keys, containsAll(['Payroll', 'Rent Schedule']));
    final payroll = planBook.tables['Payroll']!.rows;
    final rent = planBook.tables['Rent Schedule']!.rows;
    expect('${payroll.last[6]!.value}', anyOf('108000', '108000.0'));
    expect('${payroll.last[8]!.value}', 'ยังไม่ครบ');
    expect('${rent.last[6]!.value}', anyOf('79500', '79500.0'));
    expect('${rent.last[8]!.value}', anyOf('3975', '3975.0'));
    expect('${rent.last[9]!.value}', anyOf('75525', '75525.0'));
    if (Platform.environment['ACCOUNTING_WORKBOOK_OUTPUT'] != null) {
      final destination =
          File(Platform.environment['ACCOUNTING_WORKBOOK_OUTPUT']!);
      await destination.parent.create(recursive: true);
      await destination.writeAsBytes(
          archive.files.singleWhere((f) => f.name.startsWith('09_')).content);
    }
    // Optional review artifact uses the actual reference plan only, never mock DB records.
    if (Platform.environment['ACCOUNTING_PREVIEW_OUTPUT'] != null) {
      final bytes = await AccountingPackPdf()
          .generate([planBook], start: start, end: end);
      final destination =
          File(Platform.environment['ACCOUNTING_PREVIEW_OUTPUT']!);
      await destination.parent.create(recursive: true);
      await destination.writeAsBytes(bytes);
    }
  });
  test(
      'bad plan prevents publishing an incomplete pack or leaving preview files',
      () async {
    final zip = await service.exportMonthlyAccountingPack(start, end,
        includePreview: true,
        expensePlan: [
          {'grossAmount': double.nan, 'whtRate': 0}
        ]);
    expect(zip, isNull);
    expect(service.lastPreviewPath, isNull);
    expect(output.listSync(), isEmpty);
  });
  test(
      'plan migration backs up the original and never overwrites subsequent edits',
      () async {
    const original = '[{"id":"custom_old","grossAmount":99}]';
    SharedPreferences.setMockInitialValues(
        {'tax_family_expense_items_v2': original});
    final prefs = await SharedPreferences.getInstance();
    final migrated = await loadAccountingPlan(prefs);
    expect(migrated.length, 11);
    expect(prefs.getString('tax_plan_before_pages_4_5_2026'), original);
    migrated.first['grossAmount'] = 12345;
    await prefs.setString('tax_family_expense_items_v2', jsonEncode(migrated));
    expect((await loadAccountingPlan(prefs)).first['grossAmount'], 12345);
    expect(prefs.getString('tax_plan_before_pages_4_5_2026'), original);
  });
  test('pending tax survives the UI model round trip', () {
    final salary = accountingPlanReference2026()
        .firstWhere((r) => r['category'] == 'SALARY');
    final item = TaxExpenseItem.fromJson(salary);
    expect(item.whtPending, isTrue);
    expect(item.toJson()['whtPending'], isTrue);
    expect(item.grossAmount, 15000);
  });
  test(
      'statement originals survive packing, and equal basenames remain distinct',
      () async {
    final one = File('${output.path}/one/statement.csv');
    final two = File('${output.path}/two/statement.csv');
    await one.parent.create();
    await two.parent.create();
    await one.writeAsString('date,amount\r\n2026-11-01,500\r\n');
    await two.writeAsString('date,amount\r\n2026-11-02,600\r\n');
    final zip = await service
        .exportMonthlyAccountingPack(start, end, bankStatements: [one, two]);
    expect(zip, isNotNull, reason: service.lastError);
    final archive = ZipDecoder().decodeBytes(await zip!.readAsBytes());
    expect(
        archive.files
            .singleWhere((f) => f.name == 'Bank_Statements/1_statement.csv')
            .content,
        await one.readAsBytes());
    expect(
        archive.files
            .singleWhere((f) => f.name == 'Bank_Statements/2_statement.csv')
            .content,
        await two.readAsBytes());
    expect(
        utf8.decode(archive.files
            .singleWhere((f) => f.name == '00_README.txt')
            .content),
        contains('แนบ 2 ไฟล์ต้นฉบับ'));
    expect(await one.exists(), isTrue);
  });
  test('missing statement fails visibly before exporting', () async {
    final zip = await service.exportMonthlyAccountingPack(start, end,
        bankStatements: [File('${output.path}/missing.csv')]);
    expect(zip, isNull);
    expect(output.listSync(), isEmpty);
  });
  test('company/VAT cutoff prevents legacy-period queries', () async {
    final db = ExportDb();
    final future = AccountingExportService(db: db, companyProfile: {
      'companyStart': '2027-01-01',
      'vatStart': '2027-01-01'
    });
    expect(await future.exportMonthlyAccountingPack(start, end), isNull);
    expect(future.lastError, contains('ก่อนวันเริ่ม'));
    expect(db.calls, isEmpty);
    final vat = AccountingExportService(db: db, companyProfile: {
      'companyStart': '2026-10-01', 'vatStart': '2026-11-15'});
    expect(await vat.exportMonthlyAccountingPack(start, end), isNull);
    expect(vat.lastError, contains('VAT'));
    expect(db.calls, isEmpty);
  });
  test(
      'identifier stays text including leading zero and expenses are separate from PO',
      () async {
    final plan = accountingPlanReference2026();
    plan.first['payeeIdCard'] = '0-1234-56789-01-2';
    final file = await service.buildExpensePlanReportPublic(start, end, plan);
    final rows = Excel.decodeBytes(await file!.readAsBytes())
        .tables['Rent Schedule']!
        .rows;
    final record = rows
        .firstWhere((r) => r.length > 2 && '${r[2]?.value}' == '0123456789012');
    expect(record[2]!.value, isA<TextCellValue>());
    final purchase = await service.buildPurchaseTaxReportPublic(start, end);
    final book = Excel.decodeBytes(await purchase!.readAsBytes());
    expect(book.tables, contains('ค่าใช้จ่าย POS'));
    expect('${book.tables['ค่าใช้จ่าย POS']!.rows.last[5]!.value}', '1234.56');
  });
}
