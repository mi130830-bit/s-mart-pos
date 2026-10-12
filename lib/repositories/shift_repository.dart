import 'package:flutter/foundation.dart';
import '../services/mysql_service.dart';
import '../services/sales/payment_totals_service.dart';

class ShiftSummary {
  final int? id;
  final DateTime openedAt;
  final DateTime closedAt;
  final String? closedBy;
  final double openingCash;
  final double expectedCash;
  final double actualCash;
  final double difference;
  final double totalSales;
  final double totalCash;
  final double totalTransfer;
  final double totalCredit;
  final double expenseAmount;
  final String note;

  ShiftSummary({
    this.id,
    required this.openedAt,
    required this.closedAt,
    this.closedBy,
    required this.openingCash,
    required this.expectedCash,
    required this.actualCash,
    required this.difference,
    required this.totalSales,
    required this.totalCash,
    required this.totalTransfer,
    required this.totalCredit,
    required this.expenseAmount,
    this.note = '',
  });
}

class ShiftRepository {
  final MySQLService _db;
  ShiftRepository({MySQLService? db}) : _db = db ?? MySQLService();

  /// ดึงข้อมูลการปิดกะล่าสุด (ถ้าไม่มีให้คืนค่าเป็นต้นวันหรือ null)
  Future<DateTime?> getLastShiftClosingTime() async {
    if (!_db.isConnected()) await _db.connect();
    
    try {
      final res = await _db.query('SELECT closedAt FROM shift_summary ORDER BY closedAt DESC LIMIT 1');
      if (res.isNotEmpty) {
        return DateTime.parse(res.first['closedAt'].toString());
      }
    } catch (e) {
      debugPrint('Error getting last shift closing time: $e');
    }
    
    // ถ้าไม่มีให้คืนค่า start of day ของวันนี้
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 0, 0, 0);
  }

  /// คำนวณรายรับทั้งหมดตั้งแต่เวลาที่เปิดกะ (หรือหลังจากกะล่าสุด)
  Future<Map<String, double>> getShiftTotals(DateTime start) async {
    if (!_db.isConnected()) await _db.connect();

    double totalSales = 0.0;
    double totalCash = 0.0;
    double totalTransfer = 0.0;
    double totalCredit = 0.0;
    
    // 1. ดึงข้อมูลจากตาราง order
    try {
      final orderRes = await PaymentTotalsService(_db).byOrder(start, DateTime.now());
      
      for (var row in orderRes) {
        final totals = row['totals'] as Map<String, double>;
        if (totals.containsKey('UNKNOWN')) {
          throw StateError('บิล #${row['id']} มีช่องทางชำระไม่ชัดเจน กรุณาตรวจสอบก่อนปิดกะ');
        }
        totalSales += row['grandTotal'] as double;
        totalCash += totals['CASH'] ?? 0;
        totalTransfer += totals['TRANSFER'] ?? 0;
        totalCredit += totals['CREDIT'] ?? 0;
      }
    } catch (e) {
      debugPrint('Error calculating shift order totals: $e');
      rethrow;
    }

    // 2. ดึงข้อมูลจากตารางชำระหนี้ (debt_payment_receipt และ debtor_transaction สำหรับประวัติเก่า)
    // การรับชำระหนี้จะถือเป็นการรับเงินเข้าลิ้นชัก/บัญชี (แต่ไม่นับเป็นยอดขายซ้ำ)
    try {
      // 2.1 ดึงจากตารางหลักฐานการรับชำระหนี้ใหม่ (แยก netCash และ transfer ชัดเจน)
      final receiptRes = await _db.query(
        '''
        SELECT netCash, transferAmount, paymentMethod
        FROM debt_payment_receipt
        WHERE createdAt >= :start 
          AND status = 'COMPLETED'
        ''',
        {'start': start.toIso8601String()}
      );
      
      for (var row in receiptRes) {
        double netCash = double.tryParse(row['netCash'].toString()) ?? 0.0;
        double xfer = double.tryParse(row['transferAmount'].toString()) ?? 0.0;
        totalCash += netCash;
        totalTransfer += xfer;
      }

      // 2.2 สำหรับรายการเก่าที่ไม่มี receiptId (Legacy support)
      final legacyDebtRes = await _db.query(
        '''
        SELECT amount, paymentMethod
        FROM debtor_transaction
        WHERE createdAt >= :start 
          AND transactionType = 'DEBT_PAYMENT' 
          AND (isDeleted = 0 OR isDeleted IS NULL)
          AND (receiptId IS NULL OR receiptId = 0)
        ''',
        {'start': start.toIso8601String()}
      );

      for (var row in legacyDebtRes) {
        double amount = (double.tryParse(row['amount'].toString()) ?? 0.0).abs();
        final pm = row['paymentMethod']?.toString().toUpperCase() ?? '';
        if (pm == 'TRANSFER' || pm == 'QR') {
          totalTransfer += amount;
        } else {
          totalCash += amount;
        }
      }
    } catch (e) {
      debugPrint('Error calculating shift debt totals: $e');
    }

    return {
      'totalSales': totalSales,
      'totalCash': totalCash,
      'totalTransfer': totalTransfer,
      'totalCredit': totalCredit,
    };
  }

  /// บันทึกข้อมูลปิดกะใหม่ลงตาราง shift_summary
  Future<bool> closeShift(ShiftSummary summary) async {
    if (!_db.isConnected()) await _db.connect();

    try {
      const sql = '''
        INSERT INTO shift_summary (
          openedAt, closedAt, closedBy, 
          openingCash, expectedCash, actualCash, difference, 
          totalSales, totalCash, totalTransfer, totalCredit, 
          expenseAmount, note, createdAt
        ) VALUES (
          :openedAt, :closedAt, :closedBy,
          :openingCash, :expectedCash, :actualCash, :difference,
          :totalSales, :totalCash, :totalTransfer, :totalCredit,
          :expenseAmount, :note, NOW()
        )
      ''';
      
      await _db.execute(sql, {
        'openedAt': summary.openedAt.toIso8601String(),
        'closedAt': summary.closedAt.toIso8601String(),
        'closedBy': summary.closedBy, // User ID or null
        'openingCash': summary.openingCash,
        'expectedCash': summary.expectedCash,
        'actualCash': summary.actualCash,
        'difference': summary.difference,
        'totalSales': summary.totalSales,
        'totalCash': summary.totalCash,
        'totalTransfer': summary.totalTransfer,
        'totalCredit': summary.totalCredit,
        'expenseAmount': summary.expenseAmount,
        'note': summary.note,
      });
      return true;
    } catch (e) {
      debugPrint('Error closing shift: $e');
      return false;
    }
  }
}
