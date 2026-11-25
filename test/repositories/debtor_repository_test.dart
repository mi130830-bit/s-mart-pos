// ignore_for_file: lines_longer_than_80_chars
// ============================================================
// Unit Tests: DebtorRepository — Debt Calculation Logic
//
// เป้าหมาย: ตรวจสอบว่า Logic การคำนวณยอดหนี้ถูกต้อง 100%
// โดยใช้ StatefulMockMySQLService ที่ควบคุม Response ได้
// ============================================================
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:decimal/decimal.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';

import 'package:pos_desktop/models/billing_note.dart';
import 'package:pos_desktop/models/billing_note_item.dart';
import 'package:pos_desktop/models/customer.dart';
import 'package:pos_desktop/models/debtor_transaction.dart';
import 'package:pos_desktop/repositories/billing_repository.dart';
import 'package:pos_desktop/repositories/debtor_repository.dart';
import 'package:pos_desktop/services/mysql_service.dart';
import 'package:pos_desktop/state/debt_payment_controller.dart';

// ---------------------------------------------------------------------------
// Stateful Mock — จำค่าที่ถูก execute/query ล่าสุดเอาไว้
// ---------------------------------------------------------------------------

class _MockResultSet implements IResultSet {
  @override
  BigInt get lastInsertID => BigInt.from(1);

  @override
  dynamic noSuchMethod(Invocation inv) => super.noSuchMethod(inv);
}

/// Mock ที่ "ฉลาด": ส่ง Response ตามชนิดของ SQL ที่ถาม
/// และบันทึก params ทุกตัวไว้ให้ test ตรวจสอบ
class StatefulMockDB implements MySQLService {
  // --- State ที่ test กำหนด ---
  /// ยอดหนี้ปัจจุบันของลูกค้า (mock currentDebt ใน DB)
  double customerDebt;

  /// ข้อมูล debtor_transaction ที่จะตอบกลับ (สำหรับ deleteTransaction / restoreTransaction)
  Map<String, dynamic>? transactionRow;

  /// ข้อมูล order ที่จะตอบกลับ (สำหรับ paySpecificBill / processBatchPayment)
  Map<String, dynamic>? orderRow;

  StatefulMockDB({
    this.customerDebt = 0.0,
    this.transactionRow,
    this.orderRow,
  });

  // --- สิ่งที่ test จะตรวจสอบ ---
  final List<String> executedSqls = [];
  final List<Map<String, dynamic>> executedParams = [];

  void _record(String sql, Map<String, dynamic>? params) {
    executedSqls.add(sql);
    executedParams.add(params ?? {});
  }

  @override
  Future<void> connect() async {}

  @override
  bool isConnected() => true;

  @override
  Future<T> runExclusiveTransaction<T>(Future<T> Function() action) => action();

  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) async {
    _record(sql, params);
    if (sql.contains('UPDATE debtor_transaction') && transactionRow != null) {
      final txAmt = double.tryParse('${transactionRow!['amount']}') ?? 0.0;
      if (sql.contains('SET isDeleted = 1')) {
        transactionRow!['isDeleted'] = 1;
        customerDebt -= txAmt;
      } else if (sql.contains('SET isDeleted = 0')) {
        transactionRow!['isDeleted'] = 0;
        customerDebt += txAmt;
      }
    }
    return _MockResultSet();
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    _record(sql, params);

    // --- ตอบ SUM(dt.amount) สำหรับ recompute จาก ledger ---
    if (sql.contains('SELECT SUM(dt.amount) as total')) {
      return [
        {'total': customerDebt},
      ];
    }

    // --- ตอบ currentDebt สำหรับ customer query ---
    if (sql.contains('SELECT currentDebt FROM customer')) {
      return [
        {'currentDebt': customerDebt},
      ];
    }

    // --- ตอบ debtor_transaction (สำหรับ deleteTransaction / restoreTransaction) ---
    if (sql.contains('FROM debtor_transaction WHERE id')) {
      return transactionRow != null ? [transactionRow!] : [];
    }

    if (sql.contains('AS maxSeq FROM debt_payment_receipt')) {
      return [
        {'maxSeq': 0},
      ];
    }

    // --- ตอบ order (สำหรับ paySpecificBill / processBatchPayment) ---
    if (sql.contains("FROM `order` WHERE id")) {
      return orderRow != null ? [orderRow!] : [];
    }

    // ORDER details สำหรับ processBatchPayment loop
    if (sql.contains('SELECT grandTotal, received')) {
      return orderRow != null ? [orderRow!] : [];
    }

    return [];
  }

  @override
  dynamic noSuchMethod(Invocation inv) => super.noSuchMethod(inv);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // เริ่ม Flutter binding ก่อน เพื่อป้องกัน Warning จาก TelegramService
  // ที่ใช้ SharedPreferences (ต้องการ ServicesBinding) ใน _notifyTelegram()
  TestWidgetsFlutterBinding.ensureInitialized();

  // =========================================================================
  // GROUP 1: transactDebt — Core Balance Calculation
  // =========================================================================
  group('transactDebt — Core Balance Calculation', () {
    test('1. คำนวณ balanceAfter = balanceBefore + amountChange ถูกต้อง',
        () async {
      // Arrange: ลูกค้ามีหนี้ 500 บาท, เพิ่มหนี้ 200 บาท
      final db = StatefulMockDB(customerDebt: 500.0);
      final repo = DebtorRepository(dbService: db);

      // Act
      final result = await repo.transactDebt(
        customerId: 1,
        amountChange: Decimal.parse('200.00'),
        transactionType: 'CREDIT_SALE',
        note: 'ขายเชื่อ',
      );

      // Assert: balanceAfter ต้องเท่ากับ 700
      expect(result, equals(Decimal.parse('700.00')),
          reason: 'balanceAfter = 500 + 200 = 700');
    });

    test('2. transactDebt ส่งค่า balanceAfter ที่ถูกต้องใน UPDATE customer',
        () async {
      // Arrange: หนี้เดิม 1000, ชำระ 300
      final db = StatefulMockDB(customerDebt: 1000.0);
      final repo = DebtorRepository(dbService: db);

      await repo.transactDebt(
        customerId: 5,
        amountChange: Decimal.parse('-300.00'),
        transactionType: 'PAYMENT',
        note: 'ชำระหนี้',
      );

      // หา UPDATE customer ใน executedParams
      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      expect(updateIdx, greaterThan(-1), reason: 'ต้องมีการ UPDATE customer');

      final updateParams = db.executedParams[updateIdx];
      // balanceAfter = 1000 - 300 = 700
      expect(updateParams['bal'], closeTo(700.0, 0.001),
          reason: 'UPDATE ต้องใช้ค่า 700 (1000 - 300)');
      expect(updateParams['id'], equals(5));
    });

    test('3. transactDebt บันทึก balanceBefore และ balanceAfter ใน Log ถูกต้อง',
        () async {
      // Arrange: หนี้เดิม 250
      final db = StatefulMockDB(customerDebt: 250.0);
      final repo = DebtorRepository(dbService: db);

      await repo.transactDebt(
        customerId: 2,
        amountChange: Decimal.parse('150.00'),
        transactionType: 'CREDIT_SALE',
        note: 'Test',
        orderId: 99,
      );

      // หา INSERT INTO debtor_transaction
      final insertIdx = db.executedSqls
          .indexWhere((s) => s.contains('INSERT INTO debtor_transaction'));
      expect(insertIdx, greaterThan(-1), reason: 'ต้องมี INSERT log');

      final logParams = db.executedParams[insertIdx];
      expect(logParams['bBefore'], closeTo(250.0, 0.001),
          reason: 'balanceBefore ต้องเป็น 250');
      expect(logParams['bAfter'], closeTo(400.0, 0.001),
          reason: 'balanceAfter ต้องเป็น 400 (250 + 150)');
      expect(logParams['oid'], equals(99));
      expect(logParams['type'], equals('CREDIT_SALE'));
    });

    test('4. หนี้เริ่มต้น 0 — transactDebt คำนวณถูกต้อง', () async {
      final db = StatefulMockDB(customerDebt: 0.0);
      final repo = DebtorRepository(dbService: db);

      final result = await repo.transactDebt(
        customerId: 3,
        amountChange: Decimal.parse('999.99'),
        transactionType: 'CREDIT_SALE',
        note: 'ลูกค้าใหม่',
      );

      expect(result, equals(Decimal.parse('999.99')));
    });
  });

  // =========================================================================
  // GROUP 2: addDebt — ส่งค่าบวก (เพิ่มหนี้)
  // =========================================================================
  group('addDebt — เพิ่มหนี้ลูกค้า', () {
    test('5. addDebt ส่ง amountChange เป็นค่าบวกเสมอ', () async {
      final db = StatefulMockDB(customerDebt: 0.0);
      final repo = DebtorRepository(dbService: db);

      await repo.addDebt(customerId: 1, orderId: 10, amount: 500.0);

      // ตรวจสอบ UPDATE customer
      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      expect(updateIdx, greaterThan(-1));

      final bal = db.executedParams[updateIdx]['bal'] as double;
      expect(bal, greaterThan(0), reason: 'addDebt ต้องเพิ่มหนี้ (ค่าบวก)');
      expect(bal, closeTo(500.0, 0.001));
    });

    test('6. addDebt บันทึก transactionType = CREDIT_SALE', () async {
      final db = StatefulMockDB(customerDebt: 0.0);
      final repo = DebtorRepository(dbService: db);

      final success =
          await repo.addDebt(customerId: 10, orderId: 20, amount: 300.0);

      expect(success, isTrue);

      final insertIdx = db.executedSqls
          .indexWhere((s) => s.contains('INSERT INTO debtor_transaction'));
      expect(insertIdx, greaterThan(-1));
      expect(db.executedParams[insertIdx]['type'], equals('CREDIT_SALE'));
    });
  });

  // =========================================================================
  // GROUP 3: payDebt — ส่งค่าลบ (ลดหนี้)
  // =========================================================================
  group('payDebt — ชำระหนี้ลูกค้า', () {
    test('7. payDebt ส่ง amountChange เป็นค่าลบ (ลดหนี้)', () async {
      final db = StatefulMockDB(customerDebt: 800.0);
      final repo = DebtorRepository(dbService: db);

      await repo.payDebt(customerId: 1, amount: 300.0);

      // UPDATE customer: balanceAfter = 800 - 300 = 500
      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      expect(updateIdx, greaterThan(-1));

      final bal = db.executedParams[updateIdx]['bal'] as double;
      expect(bal, closeTo(500.0, 0.001),
          reason: 'หนี้หลังชำระ = 800 - 300 = 500');
    });

    test(
        '8. payDebt: ถ้าส่ง amount ติดลบมา ก็ต้องยัง "ลดหนี้" ได้ (safety negate)',
        () async {
      // เหตุผล: payDebt ใช้ amount.abs() ป้องกัน sign ผิด
      final db = StatefulMockDB(customerDebt: 1000.0);
      final repo = DebtorRepository(dbService: db);

      // ส่ง -200 แต่ logic ต้อง negate เป็น -200 อยู่ดี (ลดหนี้ 200)
      await repo.payDebt(customerId: 1, amount: -200.0);

      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      final bal = db.executedParams[updateIdx]['bal'] as double;

      // ไม่ว่า amount จะ positive หรือ negative ต้องลดหนี้ 200
      expect(bal, closeTo(800.0, 0.001),
          reason: 'ไม่ว่า input จะเป็น +200 หรือ -200 → หนี้ต้องลดลง 200');
    });
  });

  // =========================================================================
  // GROUP 4: deleteTransaction — Soft Delete & Revert Balance
  // =========================================================================
  group('deleteTransaction — ลบรายการและย้อน Balance', () {
    test('9. ลบ CREDIT_SALE (+500) → หนี้ลดลง: newDebt = 800 - 500 = 300',
        () async {
      // Arrange:  หนี้ปัจจุบัน 800, กำลังลบ transaction ที่มี amount = +500 (เชื่อ)
      final db = StatefulMockDB(
        customerDebt: 800.0,
        transactionRow: {
          'id': 1,
          'customerId': '7',
          'amount': '500.0',
          'transactionType': 'CREDIT_SALE',
        },
      );
      final repo = DebtorRepository(dbService: db);

      final success = await repo.deleteTransaction(1);
      expect(success, isTrue);

      // หา UPDATE customer
      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      expect(updateIdx, greaterThan(-1));
      // newDebt = currentDebt - amount = 800 - 500 = 300
      expect(db.executedParams[updateIdx]['bal'], closeTo(300.0, 0.001),
          reason: 'ลบ credit sale → หนี้ลดลง');
    });

    test('10. ลบ PAYMENT (-300) → หนี้เพิ่มขึ้น: newDebt = 500 - (-300) = 800',
        () async {
      // ถ้าลบรายการ "จ่ายหนี้" → หนี้ต้องเพิ่มกลับมา
      final db = StatefulMockDB(
        customerDebt: 500.0,
        transactionRow: {
          'id': 2,
          'customerId': '7',
          'amount': '-300.0', // payment ถูกเก็บเป็นค่าลบ
          'transactionType': 'PAYMENT',
        },
      );
      final repo = DebtorRepository(dbService: db);

      await repo.deleteTransaction(2);

      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      // newDebt = 500 - (-300) = 800
      expect(db.executedParams[updateIdx]['bal'], closeTo(800.0, 0.001),
          reason: 'ลบ payment → หนี้เพิ่มกลับ');
    });

    test('11. deleteTransaction ทำ Soft Delete (isDeleted = 1) ไม่ใช่ลบจริง',
        () async {
      final db = StatefulMockDB(
        customerDebt: 200.0,
        transactionRow: {
          'id': 5,
          'customerId': '3',
          'amount': '100.0',
          'transactionType': 'CREDIT_SALE',
        },
      );
      final repo = DebtorRepository(dbService: db);

      await repo.deleteTransaction(5);

      final hasSoftDelete =
          db.executedSqls.any((s) => s.contains('isDeleted = 1'));
      expect(hasSoftDelete, isTrue,
          reason: 'ต้อง Soft Delete (isDeleted = 1) ไม่ใช่ DELETE จริง');

      final hasHardDelete =
          db.executedSqls.any((s) => s.contains('DELETE FROM'));
      expect(hasHardDelete, isFalse, reason: 'ห้าม DELETE ตรงๆ');
    });
  });

  // =========================================================================
  // GROUP 5: restoreTransaction — กู้คืนและ Re-Apply Balance
  // =========================================================================
  group('restoreTransaction — กู้คืนรายการ', () {
    test(
        '12. กู้คืน CREDIT_SALE (+500) → หนี้เพิ่มขึ้น: newDebt = 300 + 500 = 800',
        () async {
      // ตรงข้ามกับ deleteTransaction
      final db = StatefulMockDB(
        customerDebt: 300.0,
        transactionRow: {
          'id': 3,
          'customerId': '8',
          'amount': '500.0',
          'isDeleted': 1,
        },
      );
      final repo = DebtorRepository(dbService: db);

      final success = await repo.restoreTransaction(3);
      expect(success, isTrue);

      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      // newDebt = currentDebt + amount = 300 + 500 = 800
      expect(db.executedParams[updateIdx]['bal'], closeTo(800.0, 0.001),
          reason: 'restoreTransaction ต้อง re-apply หนี้กลับมา');
    });

    test('13. กู้คืน PAYMENT (-300) → หนี้ลดลง: newDebt = 800 + (-300) = 500',
        () async {
      final db = StatefulMockDB(
        customerDebt: 800.0,
        transactionRow: {
          'id': 4,
          'customerId': '8',
          'amount': '-300.0',
          'isDeleted': 1,
        },
      );
      final repo = DebtorRepository(dbService: db);

      await repo.restoreTransaction(4);

      final updateIdx = db.executedSqls
          .indexWhere((s) => s.contains('UPDATE customer SET currentDebt'));
      // newDebt = 800 + (-300) = 500
      expect(db.executedParams[updateIdx]['bal'], closeTo(500.0, 0.001),
          reason: 'restore payment → หนี้ลดลง (re-apply การชำระ)');
    });
  });

  // =========================================================================
  // GROUP 6: processBatchPayment — จ่ายหลายบิล
  // =========================================================================
  group('processBatchPayment — ชำระหนี้หลายบิล', () {
    test('14. จ่าย 1 บิลครบ → UPDATE order received = grandTotal และปิดบิล',
        () async {
      // Order 10: grandTotal 500, received 0 → ยอดค้าง 500
      // จ่าย 500 → ปิดบิลครบ
      final db = StatefulMockDB(
        customerDebt: 500.0,
        orderRow: {'grandTotal': '500.0', 'received': '0.0'},
      );
      final repo = DebtorRepository(dbService: db);

      final success = await repo.processBatchPayment(
        customerId: 1,
        payAmount: 500.0,
        orderIds: [10],
      );

      expect(success, isTrue);

      // ตรวจว่า UPDATE order received ถูกเรียก
      final updateOrder =
          db.executedSqls.any((s) => s.contains("UPDATE `order` SET received"));
      expect(updateOrder, isTrue, reason: 'ต้องอัปเดต order.received');

      // ตรวจว่าปิดบิล (COMPLETED)
      final closedBill =
          db.executedSqls.any((s) => s.contains("status = 'COMPLETED'"));
      expect(closedBill, isTrue, reason: 'จ่ายครบต้องปิดบิล COMPLETED');
    });

    test('15. จ่ายบางส่วน → ยอดที่ assign ลดลง แต่ไม่ปิดบิล', () async {
      // Order 20: grandTotal 1000, received 0 → ยอดค้าง 1000
      // จ่ายแค่ 400 → เหลือ 600
      final db = StatefulMockDB(
        customerDebt: 1000.0,
        orderRow: {'grandTotal': '1000.0', 'received': '0.0'},
      );
      final repo = DebtorRepository(dbService: db);

      final success = await repo.processBatchPayment(
        customerId: 2,
        payAmount: 400.0,
        orderIds: [20],
      );

      expect(success, isTrue);

      // ต้องไม่ปิดบิล
      final closedBill =
          db.executedSqls.any((s) => s.contains("status = 'COMPLETED'"));
      expect(closedBill, isFalse, reason: 'จ่ายบางส่วน ห้ามปิดบิล COMPLETED');
    });

    test('16. บิลที่ชำระครบแล้ว (outstanding <= 0.01) ต้องถูกข้าม', () async {
      // Order: grandTotal 500, received 500 → ไม่มีค้าง
      final db = StatefulMockDB(
        customerDebt: 0.0,
        orderRow: {'grandTotal': '500.0', 'received': '500.0'},
      );
      final repo = DebtorRepository(dbService: db);

      await repo.processBatchPayment(
        customerId: 3,
        payAmount: 200.0,
        orderIds: [30],
      );

      // ไม่ควรมีการ UPDATE order (เพราะข้ามบิลที่จ่ายแล้ว)
      final updatedOrder = db.executedSqls
          .where((s) => s.contains("UPDATE `order` SET received"))
          .toList();
      expect(updatedOrder.isEmpty, isTrue,
          reason: 'บิลที่จ่ายแล้วต้องถูกข้าม ไม่ควร UPDATE');
    });

    test('17. transactDebt ถูกเรียกครั้งเดียวสำหรับยอดรวมทั้งหมด', () async {
      // ตรวจว่า processBatchPayment เรียก transactDebt 1 ครั้ง
      // (ไม่ใช่ทีละบิล) ตามหลักการ Ledger Cleanliness
      final db = StatefulMockDB(
        customerDebt: 1000.0,
        orderRow: {'grandTotal': '300.0', 'received': '0.0'},
      );
      final repo = DebtorRepository(dbService: db);

      await repo.processBatchPayment(
        customerId: 4,
        payAmount: 300.0,
        orderIds: [41],
      );

      // ต้องมี INSERT INTO debtor_transaction เพียง 1 ครั้ง
      final insertCount = db.executedSqls
          .where((s) => s.contains('INSERT INTO debtor_transaction'))
          .length;
      expect(insertCount, equals(1),
          reason: 'บันทึก debt transaction 1 รายการต่อการชำระทั้งหมด');
    });
  });

  // =========================================================================
  // GROUP 7: DebtPaymentController — คำนวณยอดหนี้ค้างจริงเมื่อเลือกบิล
  // =========================================================================
  group('DebtPaymentController — partial payment bill selection', () {
    test('18. เลือกบิลที่ชำระบางส่วนไปแล้ว ต้องคืนยอดคงค้างจริงจาก orderRemainingMap', () {
      final db = _InMemoryDebtBillingDB();
      final controller = DebtPaymentController(debtRepo: DebtorRepository(dbService: db));
      final customer = Customer(
        id: 1,
        memberCode: 'C001',
        firstName: 'สมชาย',
        currentPoints: 0,
        currentDebt: 2600.0,
      );
      final ledger = [
        DebtorTransaction(
          id: 11,
          customerId: 1,
          orderId: 101,
          type: 'CREDIT_SALE',
          amount: Decimal.parse('1000.00'),
          balanceBefore: Decimal.zero,
          balanceAfter: Decimal.parse('1000.00'),
          note: 'บิล #101',
          createdAt: DateTime(2026, 11, 20),
        ),
        DebtorTransaction(
          id: 12,
          customerId: 1,
          orderId: 102,
          type: 'CREDIT_SALE',
          amount: Decimal.parse('2000.00'),
          balanceBefore: Decimal.parse('1000.00'),
          balanceAfter: Decimal.parse('3000.00'),
          note: 'บิล #102',
          createdAt: DateTime(2026, 11, 21),
        ),
      ];

      // บิล #101 ยอดเต็ม 1000 แต่ชำระไปแล้ว 400 เหลือค้างจริง 600
      final amountSingle = controller.calculateDefaultAmount(
        customer,
        ledger,
        {11},
        orderRemainingMap: {101: 600.0, 102: 2000.0},
      );
      expect(amountSingle, closeTo(600.0, 0.001));

      // เลือกทั้ง 2 บิล: 600 + 2000 = 2600
      final amountBoth = controller.calculateDefaultAmount(
        customer,
        ledger,
        {11, 12},
        orderRemainingMap: {101: 600.0, 102: 2000.0},
      );
      expect(amountBoth, closeTo(2600.0, 0.001));
    });

    test('19. Fallback จาก ledger เมื่อไม่มี orderRemainingMap และไม่เกินหนี้สุทธิลูกค้า', () {
      final db = _InMemoryDebtBillingDB();
      final controller = DebtPaymentController(debtRepo: DebtorRepository(dbService: db));
      final customer = Customer(
        id: 1,
        memberCode: 'C001',
        firstName: 'สมชาย',
        currentPoints: 0,
        currentDebt: 500.0, // มีลดหนี้/จ่ายลอยเพิ่มจนหนี้รวมเหลือ 500
      );
      final ledger = [
        DebtorTransaction(
          id: 21,
          customerId: 1,
          orderId: 201,
          type: 'CREDIT_SALE',
          amount: Decimal.parse('1000.00'),
          balanceBefore: Decimal.zero,
          balanceAfter: Decimal.parse('1000.00'),
          note: 'บิล #201',
          createdAt: DateTime(2026, 11, 20),
        ),
        DebtorTransaction(
          id: 22,
          customerId: 1,
          orderId: 201,
          type: 'DEBT_PAYMENT',
          amount: Decimal.parse('-350.00'),
          balanceBefore: Decimal.parse('1000.00'),
          balanceAfter: Decimal.parse('650.00'),
          note: 'จ่ายบางส่วน #201',
          createdAt: DateTime(2026, 11, 21),
        ),
      ];

      // 1000 - 350 = 650 แต่ถูกจำกัดไม่เกินหนี้สุทธิลูกค้า 500
      final cappedAmount = controller.calculateDefaultAmount(customer, ledger, {21});
      expect(cappedAmount, closeTo(500.0, 0.001));
    });
  });

  // =========================================================================
  // GROUP 8: Partial Debt Payment & Dynamic Billing Note Offset (End-to-End)
  // =========================================================================
  group('Partial Debt Payment & Dynamic Billing Note Offset', () {
    test('20. สร้างใบวางบิล PENDING -> ชำระบางส่วน -> ใบวางบิลหักลบกลบหนี้อัตโนมัติ -> ชำระเพิ่มจนครบเป็น PAID', () async {
      final db = _InMemoryDebtBillingDB();
      db.seedCustomer(id: 1, firstName: 'วิชัย', currentDebt: 0.0);
      db.seedOrder(id: 101, customerId: 1, grandTotal: 1000.0, received: 0.0, status: 'UNPAID');
      db.seedOrder(id: 102, customerId: 1, grandTotal: 2000.0, received: 0.0, status: 'UNPAID');

      final debtorRepo = DebtorRepository(dbService: db);
      final billingRepo = BillingRepository(dbService: db);

      // 1. ตั้งหนี้ขายเชื่อ 2 บิล รวม 3,000 บาท
      await debtorRepo.addDebt(customerId: 1, orderId: 101, amount: 1000.0);
      await debtorRepo.addDebt(customerId: 1, orderId: 102, amount: 2000.0);
      expect(db.customers[1]!['currentDebt'], closeTo(3000.0, 0.001));

      // 2. ออกใบวางบิล 3,000 บาท (ยังไม่กดจ่าย: PENDING)
      final created = await billingRepo.createBillingNote(
        BillingNote(
          customerId: 1,
          documentNo: 'INV-2026-001',
          issueDate: DateTime(2026, 11, 25),
          dueDate: DateTime(2026, 12, 25),
          totalAmount: 3000.0,
          status: 'PENDING',
        ),
        [
          BillingNoteItem(orderId: 101, amount: 1000.0),
          BillingNoteItem(orderId: 102, amount: 2000.0),
        ],
      );
      expect(created, isTrue);

      // 3. ลูกค้ามาชำระบางส่วน 1,200 บาท
      final receipt1 = await debtorRepo.settleDebtPayment(
        customerId: 1,
        amountDue: 1200.0,
        cashReceived: 1200.0,
        transferAmount: 0.0,
        paymentMethod: 'CASH',
      );
      expect(receipt1.totalPaid, equals(Decimal.parse('1200')));
      expect(db.customers[1]!['currentDebt'], closeTo(1800.0, 0.001));
      expect(db.orders[101]!['received'], closeTo(1000.0, 0.001));
      expect(db.orders[101]!['status'], equals('COMPLETED'));
      expect(db.orders[102]!['received'], closeTo(200.0, 0.001));
      expect(db.orders[102]!['status'], equals('UNPAID'));

      // 4. เปิดดูใบวางบิลที่ยังไม่ได้กดจ่าย -> ต้องหักลบ 1,200 เหลือยอดต้องจ่ายจริง 1,800
      final notesAfterFirstPay = await billingRepo.getBillingNotes(customerId: 1);
      expect(notesAfterFirstPay.length, equals(1));
      final bn1 = notesAfterFirstPay.first;
      expect(bn1.status, equals('PENDING'));
      expect(bn1.totalAmount, closeTo(3000.0, 0.001));
      expect(bn1.effectivePaid, closeTo(1200.0, 0.001));
      expect(bn1.effectiveRemaining, closeTo(1800.0, 0.001));
      expect(bn1.isPartiallyPaid, isTrue);

      final itemsAfterFirstPay = await billingRepo.getBillingNoteItems(bn1.id!);
      expect(itemsAfterFirstPay.length, equals(2));
      expect(itemsAfterFirstPay[0]['remainingAmount'], closeTo(0.0, 0.001));
      expect(itemsAfterFirstPay[0]['paidAmount'], closeTo(1000.0, 0.001));
      expect(itemsAfterFirstPay[1]['remainingAmount'], closeTo(1800.0, 0.001));
      expect(itemsAfterFirstPay[1]['paidAmount'], closeTo(200.0, 0.001));

      // 5. กดจ่ายบางส่วนเพิ่มจากใบวางบิลอีก 800 บาท (เงินสดรับ 1,000 ทอน 200)
      final receipt2 = await billingRepo.payBillingNote(
        billingNoteId: bn1.id!,
        customerId: 1,
        amountDue: 800.0,
        cashReceived: 1000.0,
        transferAmount: 0.0,
        paymentMethod: 'CASH',
      );
      expect(receipt2.changeAmount, equals(Decimal.parse('200')));
      expect(receipt2.netCash, equals(Decimal.parse('800')));
      expect(db.customers[1]!['currentDebt'], closeTo(1000.0, 0.001));
      expect(db.orders[102]!['received'], closeTo(1000.0, 0.001));

      final notesAfterSecondPay = await billingRepo.getBillingNotes(customerId: 1);
      expect(notesAfterSecondPay.first.status, equals('PENDING'));
      expect(notesAfterSecondPay.first.effectivePaid, closeTo(2000.0, 0.001));
      expect(notesAfterSecondPay.first.effectiveRemaining, closeTo(1000.0, 0.001));

      // 6. กดจ่ายยอดที่เหลือทั้งหมด (1,000 บาท) จากใบวางบิล -> ปิดครบและไม่หักซ้ำ
      await billingRepo.payBillingNote(
        billingNoteId: bn1.id!,
        customerId: 1,
        amountDue: 1000.0,
        cashReceived: 0.0,
        transferAmount: 1000.0,
        paymentMethod: 'TRANSFER',
      );
      expect(db.customers[1]!['currentDebt'], closeTo(0.0, 0.001));
      expect(db.orders[102]!['received'], closeTo(2000.0, 0.001));
      expect(db.orders[102]!['status'], equals('COMPLETED'));

      final notesFinal = await billingRepo.getBillingNotes(customerId: 1);
      expect(notesFinal.first.status, equals('PAID'));
      expect(notesFinal.first.effectiveRemaining, closeTo(0.0, 0.001));
    });

    test('21. updateStatus PAID บนใบวางบิลที่เคยจ่ายบางส่วนแล้ว ต้องตัดเฉพาะยอดคงเหลือจริง ไม่หักหนี้ซ้ำ', () async {
      final db = _InMemoryDebtBillingDB();
      db.seedCustomer(id: 2, firstName: 'มานี', currentDebt: 0.0);
      db.seedOrder(id: 201, customerId: 2, grandTotal: 1000.0, received: 0.0, status: 'UNPAID');
      db.seedOrder(id: 202, customerId: 2, grandTotal: 1000.0, received: 0.0, status: 'UNPAID');

      final debtorRepo = DebtorRepository(dbService: db);
      final billingRepo = BillingRepository(dbService: db);

      await debtorRepo.addDebt(customerId: 2, orderId: 201, amount: 1000.0);
      await debtorRepo.addDebt(customerId: 2, orderId: 202, amount: 1000.0);

      await billingRepo.createBillingNote(
        BillingNote(
          customerId: 2,
          documentNo: 'INV-2026-002',
          issueDate: DateTime(2026, 11, 25),
          dueDate: DateTime(2026, 12, 25),
          totalAmount: 2000.0,
          status: 'PENDING',
        ),
        [
          BillingNoteItem(orderId: 201, amount: 1000.0),
          BillingNoteItem(orderId: 202, amount: 1000.0),
        ],
      );

      // ชำระบางส่วนมาก่อน 700 บาท -> เหลือค้างจริง 1,300 บาท
      await debtorRepo.paySpecificBill(orderId: 201, amount: 700.0);
      expect(db.customers[2]!['currentDebt'], closeTo(1300.0, 0.001));

      // กดเปลี่ยนสถานะเป็น PAID (ส่ง totalAmount เดิม 2000 เข้าไปตาม UI เก่า)
      final noteId = db.billingNotes.first['id'] as int;
      final ok = await billingRepo.updateStatus(noteId, 'PAID', 2000.0, 2);
      expect(ok, isTrue);

      // ต้องตัดหนี้เฉพาะ 1,300 ที่เหลือจริง ไม่ติดลบ และ order.received ไม่เกิน grandTotal
      expect(db.customers[2]!['currentDebt'], closeTo(0.0, 0.001));
      expect(db.orders[201]!['received'], closeTo(1000.0, 0.001));
      expect(db.orders[202]!['received'], closeTo(1000.0, 0.001));
      expect(db.orders[201]!['status'], equals('COMPLETED'));
      expect(db.orders[202]!['status'], equals('COMPLETED'));

      // ใบเสร็จใบล่าสุดต้องบันทึกยอดที่ตัดจริง 1,300 ไม่ใช่ 2,000
      expect(db.receipts.last['totalPaid'], closeTo(1300.0, 0.001));
    });

    test('22. จ่ายไม่ระบุบิล (payDebt) หักลบใบวางบิล และถ้ายกเลิกใบรับเงิน ใบวางบิลกลับมา PENDING', () async {
      final db = _InMemoryDebtBillingDB();
      db.seedCustomer(id: 3, firstName: 'ปิติ', currentDebt: 0.0);
      db.seedOrder(id: 301, customerId: 3, grandTotal: 1500.0, received: 0.0, status: 'UNPAID');

      final debtorRepo = DebtorRepository(dbService: db);
      final billingRepo = BillingRepository(dbService: db);

      await debtorRepo.addDebt(customerId: 3, orderId: 301, amount: 1500.0);
      await billingRepo.createBillingNote(
        BillingNote(
          customerId: 3,
          documentNo: 'INV-2026-003',
          issueDate: DateTime(2026, 11, 25),
          dueDate: DateTime(2026, 12, 25),
          totalAmount: 1500.0,
          status: 'PENDING',
        ),
        [BillingNoteItem(orderId: 301, amount: 1500.0)],
      );

      // จ่ายแบบไม่ระบุบิล 500 -> currentDebt เหลือ 1,000
      await debtorRepo.payDebt(customerId: 3, amount: 500.0);
      final notesAfterGeneralPay = await billingRepo.getBillingNotes(customerId: 3);
      expect(notesAfterGeneralPay.first.effectiveRemaining, closeTo(1000.0, 0.001));
      expect(notesAfterGeneralPay.first.effectivePaid, closeTo(500.0, 0.001));

      // จ่ายส่วนที่เหลือ 1,000 ผ่าน settleDebtPayment -> ใบวางบิลปิด PAID อัตโนมัติ
      final receipt = await debtorRepo.settleDebtPayment(
        customerId: 3,
        amountDue: 1000.0,
        cashReceived: 1000.0,
        transferAmount: 0.0,
        paymentMethod: 'CASH',
      );
      expect(db.customers[3]!['currentDebt'], closeTo(0.0, 0.001));
      expect(db.billingNotes.first['status'], equals('PAID'));

      // ยกเลิกใบรับเงิน -> ยอดหนี้คืนกลับมา 1,000 และใบวางบิลกลับมา PENDING
      final voided = await debtorRepo.voidDebtPaymentReceipt(
        receiptId: receipt.id,
        reason: 'คีย์ผิด',
        voidedBy: 1,
      );
      expect(voided, isTrue);
      expect(db.customers[3]!['currentDebt'], closeTo(1000.0, 0.001));
      final notesAfterVoid = await billingRepo.getBillingNotes(customerId: 3);
      expect(notesAfterVoid.first.status, equals('PENDING'));
      expect(notesAfterVoid.first.effectiveRemaining, closeTo(1000.0, 0.001));
    });

    test('23. BillingNote model getters คำนวณและ clamp ค่าได้ปลอดภัยแม้ totalAmount เป็น 0', () {
      final zeroNote = BillingNote(
        customerId: 1,
        documentNo: 'INV-ZERO',
        issueDate: DateTime(2026, 11, 25),
        dueDate: DateTime(2026, 12, 25),
        totalAmount: 0.0,
        paidAmount: 0.0,
        status: 'PENDING',
      );
      expect(zeroNote.effectiveRemaining, equals(0.0));
      expect(zeroNote.effectivePaid, equals(0.0));
      expect(zeroNote.isPartiallyPaid, isFalse);

      final paidNote = BillingNote(
        customerId: 1,
        documentNo: 'INV-PAID',
        issueDate: DateTime(2026, 11, 25),
        dueDate: DateTime(2026, 12, 25),
        totalAmount: 1000.0,
        paidAmount: 200.0,
        remainingAmount: 800.0,
        status: 'PAID',
      );
      expect(paidNote.effectiveRemaining, equals(0.0));
      expect(paidNote.effectivePaid, equals(1000.0));
      expect(paidNote.isPartiallyPaid, isFalse);
    });
  });
}

/// Stateful In-Memory MySQL Mock สำหรับจำลองการทำงานจริงของ DebtorRepository + BillingRepository
class _InMemoryDebtBillingDB implements MySQLService {
  final Map<int, Map<String, dynamic>> customers = {};
  final Map<int, Map<String, dynamic>> orders = {};
  final List<Map<String, dynamic>> debtorTransactions = [];
  final List<Map<String, dynamic>> receipts = [];
  final List<Map<String, dynamic>> billingNotes = [];
  final List<Map<String, dynamic>> billingNoteItems = [];

  int _txSeq = 1;
  int _receiptSeq = 1;
  int _bnSeq = 1;
  int _bniSeq = 1;

  void seedCustomer({
    required int id,
    required String firstName,
    String lastName = '',
    double currentDebt = 0.0,
  }) {
    customers[id] = {
      'id': id,
      'memberCode': 'M$id',
      'firstName': firstName,
      'lastName': lastName,
      'currentPoints': 0,
      'currentDebt': currentDebt,
      'totalSpending': 0.0,
    };
  }

  void seedOrder({
    required int id,
    required int customerId,
    required double grandTotal,
    double received = 0.0,
    String status = 'UNPAID',
  }) {
    orders[id] = {
      'id': id,
      'customerId': customerId,
      'grandTotal': grandTotal,
      'received': received,
      'status': status,
      'paymentMethod': 'credit',
      'createdAt': DateTime(2026, 11, 20).toIso8601String(),
    };
  }

  @override
  Future<void> connect() async {}

  @override
  bool isConnected() => true;

  @override
  Future<T> runExclusiveTransaction<T>(Future<T> Function() action) => action();

  @override
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) async {
    final p = params ?? {};
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (normalized.startsWith('START TRANSACTION') ||
        normalized.startsWith('COMMIT') ||
        normalized.startsWith('ROLLBACK')) {
      return _MockResultSet();
    }

    if (normalized.startsWith('UPDATE customer SET currentDebt = currentDebt + :paid')) {
      final cid = int.parse(p['cid'].toString());
      final paid = double.parse(p['paid'].toString());
      customers[cid]!['currentDebt'] =
          (double.parse(customers[cid]!['currentDebt'].toString()) + paid);
      return _MockResultSet();
    }

    if (normalized.startsWith('UPDATE customer SET currentDebt = :bal')) {
      final cid = int.parse(p['id'].toString());
      customers[cid]!['currentDebt'] = double.parse(p['bal'].toString());
      return _MockResultSet();
    }

    if (normalized.startsWith('INSERT INTO debtor_transaction')) {
      final id = _txSeq++;
      debtorTransactions.add({
        'id': id,
        'customerId': p['cid'],
        'orderId': p['oid'],
        'receiptId': p['rid'],
        'paymentMethod': p['pm'],
        'transactionType': p['type'],
        'amount': p['amt'],
        'balanceBefore': p['bBefore'],
        'balanceAfter': p['bAfter'],
        'note': p['note'],
        'isDeleted': 0,
        'createdAt': DateTime.now().toIso8601String(),
      });
      return _InMemoryResultSet(id);
    }

    if (normalized.startsWith('UPDATE debtor_transaction SET isDeleted = 1')) {
      final rid = p['rid'];
      for (final dt in debtorTransactions) {
        if (rid != null && dt['receiptId'] == rid && (dt['isDeleted'] ?? 0) == 0) {
          dt['isDeleted'] = 1;
        } else if (p['id'] != null && dt['id'] == p['id']) {
          dt['isDeleted'] = 1;
        }
      }
      return _MockResultSet();
    }

    if (normalized.startsWith('INSERT INTO debt_payment_receipt')) {
      final id = _receiptSeq++;
      receipts.add({
        'id': id,
        'receiptNo': p['no'],
        'customerId': p['cid'],
        'amountDue': p['due'],
        'cashAmount': p['cash'] ?? 0.0,
        'transferAmount': p['xfer'] ?? 0.0,
        'changeAmount': p['chg'] ?? 0.0,
        'netCash': p['netCash'] ?? 0.0,
        'totalPaid': p['paid'],
        'paymentMethod': p['pm'] ?? 'TRANSFER',
        'shiftId': p['shiftId'],
        'receivedBy': p['uid'] ?? 1,
        'status': 'COMPLETED',
        'idempotencyKey': p['idem'],
        'note': p['note'],
        'createdAt': DateTime.now().toIso8601String(),
      });
      return _InMemoryResultSet(id);
    }

    if (normalized.startsWith('UPDATE debt_payment_receipt SET status = \'VOID\'')) {
      final rid = int.parse(p['rid'].toString());
      for (final r in receipts) {
        if (r['id'] == rid) r['status'] = 'VOID';
      }
      return _MockResultSet();
    }

    if (normalized.startsWith('UPDATE `order` SET received = :recv, status = \'UNPAID\'')) {
      final oid = int.parse(p['id'].toString());
      orders[oid]!['received'] = double.parse(p['recv'].toString());
      orders[oid]!['status'] = 'UNPAID';
      return _MockResultSet();
    }

    if (normalized.startsWith('UPDATE `order` SET received = :recv')) {
      final oid = int.parse((p['id'] ?? p['oid']).toString());
      orders[oid]!['received'] = double.parse(p['recv'].toString());
      return _MockResultSet();
    }

    if (normalized.startsWith("UPDATE `order` SET status = 'COMPLETED'")) {
      final oid = int.parse((p['id'] ?? p['oid']).toString());
      orders[oid]!['status'] = 'COMPLETED';
      return _MockResultSet();
    }

    if (normalized.startsWith('INSERT INTO billing_notes')) {
      final id = _bnSeq++;
      billingNotes.add({
        'id': id,
        'customerId': p['cid'],
        'documentNo': p['docNo'],
        'issueDate': p['issue'],
        'dueDate': p['due'],
        'totalAmount': p['amt'],
        'note': p['note'],
        'status': p['status'] ?? 'PENDING',
        'createdAt': DateTime.now().toIso8601String(),
        'paymentDate': null,
      });
      return _InMemoryResultSet(id);
    }

    if (normalized.startsWith('INSERT INTO billing_note_items')) {
      final id = _bniSeq++;
      billingNoteItems.add({
        'id': id,
        'billingNoteId': p['bid'],
        'orderId': p['oid'],
        'amount': p['amt'],
      });
      return _InMemoryResultSet(id);
    }

    if (normalized.startsWith('UPDATE billing_notes SET status = ')) {
      final id = int.parse(p['id'].toString());
      for (final bn in billingNotes) {
        if (bn['id'] == id) {
          if (normalized.contains("status = 'PAID'")) {
            bn['status'] = 'PAID';
            bn['paymentDate'] ??= DateTime.now().toIso8601String();
          } else if (normalized.contains("status = 'PENDING'")) {
            bn['status'] = 'PENDING';
            bn['paymentDate'] = null;
          } else if (p['st'] != null) {
            bn['status'] = p['st'];
            if (p['st'] == 'PAID') {
              bn['paymentDate'] = DateTime.now().toIso8601String();
            } else if (p['st'] == 'PENDING') {
              bn['paymentDate'] = null;
            }
          }
        }
      }
      return _MockResultSet();
    }

    return _MockResultSet();
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? {};
    final normalized = sql.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (normalized.contains('SELECT currentDebt FROM customer')) {
      final cid = int.parse((p['id'] ?? p['cid']).toString());
      final c = customers[cid];
      return c != null ? [{'currentDebt': c['currentDebt']}] : [];
    }

    if (normalized.contains('FROM customer WHERE id')) {
      final cid = int.parse((p['id'] ?? p['cid'] ?? p['customerId']).toString());
      final c = customers[cid];
      return c != null ? [Map<String, dynamic>.from(c)] : [];
    }

    if (normalized.contains('FROM loyalty_order_award') ||
        normalized.contains('FROM loyalty_tier_settings') ||
        normalized.contains('JOIN member_tier')) {
      return [];
    }

    if (normalized.contains("transactionType = 'RETURN_CREDIT'") &&
        normalized.contains('SELECT id FROM debtor_transaction')) {
      final cid = int.parse(p['cid'].toString());
      final found = debtorTransactions.where((dt) =>
          dt['customerId'] == cid &&
          dt['transactionType'] == 'RETURN_CREDIT' &&
          (dt['isDeleted'] ?? 0) == 0);
      return found.map((e) => {'id': e['id']}).toList();
    }

    if (normalized.contains('FROM debtor_transaction WHERE receiptId = :rid')) {
      final rid = int.parse(p['rid'].toString());
      return debtorTransactions
          .where((dt) => dt['receiptId'] == rid && (dt['isDeleted'] ?? 0) == 0)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    if (normalized.contains("dt.transactionType IN ('CREDIT_SALE', 'RETURN_CREDIT')")) {
      final cid = int.parse(p['cid'].toString());
      return debtorTransactions
          .where((dt) =>
              dt['customerId'] == cid &&
              (dt['transactionType'] == 'CREDIT_SALE' ||
                  dt['transactionType'] == 'RETURN_CREDIT') &&
              (dt['isDeleted'] ?? 0) == 0)
          .map((dt) {
            final oid = dt['orderId'] as int?;
            final o = oid != null ? orders[oid] : null;
            return {
              'orderId': oid,
              'amount': dt['amount'],
              'createdAt': dt['createdAt'],
              'transactionType': dt['transactionType'],
              'grandTotal': o?['grandTotal'] ?? dt['amount'],
              'received': o?['received'] ?? 0.0,
            };
          })
          .toList();
    }

    if (normalized.contains("transactionType = 'DEBT_PAYMENT'") &&
        normalized.contains('orderId IS NOT NULL')) {
      final cid = int.parse(p['cid'].toString());
      return debtorTransactions
          .where((dt) =>
              dt['customerId'] == cid &&
              dt['transactionType'] == 'DEBT_PAYMENT' &&
              dt['orderId'] != null &&
              (dt['isDeleted'] ?? 0) == 0)
          .map((e) => {'orderId': e['orderId'], 'amount': e['amount']})
          .toList();
    }

    if (normalized.contains('SELECT COUNT(*) as c FROM debt_payment_receipt')) {
      return [
        {'c': receipts.length}
      ];
    }

    if (normalized.contains('AS maxSeq FROM debt_payment_receipt')) {
      return [
        {'maxSeq': receipts.length}
      ];
    }

    if (normalized.contains('SELECT * FROM debt_payment_receipt WHERE idempotencyKey')) {
      final key = p['key'];
      return receipts
          .where((r) => r['idempotencyKey'] == key)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    if (normalized.contains('SELECT * FROM debt_payment_receipt WHERE id = :id')) {
      final id = int.parse(p['id'].toString());
      return receipts
          .where((r) => r['id'] == id)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    if (normalized.contains('FROM `order` WHERE id')) {
      final oid = int.parse((p['id'] ?? p['oid'] ?? p['orderId']).toString());
      final o = orders[oid];
      return o != null ? [Map<String, dynamic>.from(o)] : [];
    }

    if (normalized.contains('SELECT status, customerId FROM billing_notes WHERE id = :id')) {
      final id = int.parse(p['id'].toString());
      return billingNotes
          .where((bn) => bn['id'] == id)
          .map((e) => {'status': e['status'], 'customerId': e['customerId']})
          .toList();
    }

    if (normalized.contains('SELECT orderId, amount FROM billing_note_items WHERE billingNoteId = :bid')) {
      final bid = int.parse(p['bid'].toString());
      return billingNoteItems
          .where((i) => i['billingNoteId'] == bid)
          .map((e) => {'orderId': e['orderId'], 'amount': e['amount']})
          .toList();
    }

    if (normalized.contains('FROM billing_note_items bni')) {
      final bid = int.parse(p['bid'].toString());
      return billingNoteItems.where((i) => i['billingNoteId'] == bid).map((i) {
        final oid = i['orderId'] as int?;
        final o = oid != null ? orders[oid] : null;
        return {
          ...i,
          'orderDate': o?['createdAt'],
          'orderTotal': o?['grandTotal'],
          'orderReceived': o?['received'] ?? 0.0,
          'orderStatus': o?['status'],
        };
      }).toList();
    }

    if (normalized.contains('FROM billing_notes b')) {
      final cid = p['cid'] != null ? int.tryParse(p['cid'].toString()) : null;
      return billingNotes.where((bn) {
        if (cid != null && bn['customerId'] != cid) return false;
        if (normalized.contains("b.status NOT IN ('PAID', 'CANCELLED')")) {
          return bn['status'] != 'PAID' && bn['status'] != 'CANCELLED';
        }
        if (normalized.contains("b.status = 'PAID'")) {
          return bn['status'] == 'PAID';
        }
        return true;
      }).map((bn) {
        final cust = customers[bn['customerId']];
        final items = billingNoteItems.where((i) => i['billingNoteId'] == bn['id']).toList();
        double rawRem = 0.0;
        for (final item in items) {
          final oid = item['orderId'] as int?;
          final itemAmt = double.parse(item['amount'].toString());
          if (oid == null) {
            rawRem += itemAmt;
          } else {
            final o = orders[oid];
            if (o == null) {
              rawRem += itemAmt;
            } else if (o['status'] == 'VOID') {
              rawRem += 0.0;
            } else if (itemAmt < 0) {
              rawRem += itemAmt;
            } else {
              final orderRem = math.max(
                0.0,
                double.parse(o['grandTotal'].toString()) -
                    double.parse(o['received'].toString()),
              );
              rawRem += math.min(itemAmt, orderRem);
            }
          }
        }
        return {
          ...bn,
          'firstName': cust?['firstName'] ?? '',
          'lastName': cust?['lastName'] ?? '',
          'customerCurrentDebt': cust?['currentDebt'] ?? 0.0,
          'itemCount': items.length,
          'rawRemainingAmount': rawRem,
        };
      }).toList();
    }

    return [];
  }

  @override
  dynamic noSuchMethod(Invocation inv) => super.noSuchMethod(inv);
}

class _InMemoryResultSet implements IResultSet {
  _InMemoryResultSet(this._id);
  final int _id;

  @override
  BigInt get lastInsertID => BigInt.from(_id);

  @override
  dynamic noSuchMethod(Invocation inv) => super.noSuchMethod(inv);
}
