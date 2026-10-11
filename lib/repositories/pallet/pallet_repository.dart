import 'package:flutter/foundation.dart';
import '../../models/customer_pallet_ledger_model.dart';
import '../../services/mysql_service.dart';

class PalletRepository {
  final MySQLService _db = MySQLService();

  /// ดึงสรุปยอดพาเลทคงค้างของลูกค้า (แยกตามประเภท)
  Future<List<CustomerPalletBalance>> getCustomerPalletBalances(int customerId) async {
    if (customerId <= 0) return [];
    try {
      final results = await _db.query('''
        SELECT 
          pallet_type,
          (COALESCE(SUM(qty_out), 0) - COALESCE(SUM(qty_in), 0)) AS balance,
          MAX(deposit_per_unit) AS deposit_per_unit
        FROM customer_pallet_ledger
        WHERE customer_id = :customerId
        GROUP BY pallet_type
        HAVING balance != 0
      ''', {'customerId': customerId});

      return results.map((row) {
        final type = row['pallet_type']?.toString() ?? 'WOODEN_PALLET';
        final balance = int.tryParse(row['balance']?.toString() ?? '0') ?? 0;
        final deposit = double.tryParse(row['deposit_per_unit']?.toString() ?? '0.0') ?? 0.0;
        return CustomerPalletBalance(
          customerId: customerId,
          palletType: type,
          balance: balance,
          estimatedDepositValue: balance * deposit,
        );
      }).toList();
    } catch (e) {
      debugPrint('⚠️ [PalletRepository] getCustomerPalletBalances failed: $e');
      return [];
    }
  }

  /// ดึงยอดพาเลทค้างรวมทั้งหมดของลูกค้ารายนี้ (นับทุกประเภท)
  Future<int> getTotalPendingPallets(int customerId) async {
    if (customerId <= 0) return 0;
    try {
      final results = await _db.query('''
        SELECT COALESCE(SUM(qty_out), 0) - COALESCE(SUM(qty_in), 0) AS total_pending
        FROM customer_pallet_ledger
        WHERE customer_id = :customerId
      ''', {'customerId': customerId});

      if (results.isEmpty) return 0;
      final val = int.tryParse(results.first['total_pending']?.toString() ?? '0') ?? 0;
      return val > 0 ? val : 0;
    } catch (e) {
      debugPrint('⚠️ [PalletRepository] getTotalPendingPallets failed: $e');
      return 0;
    }
  }

  /// บันทึกการส่งพาเลทออกไปให้ลูกค้า (Pallet Out)
  Future<bool> recordPalletOut({
    required int customerId,
    String palletType = 'WOODEN_PALLET',
    required int qtyOut,
    int? orderId,
    String? jobId,
    int? driverId,
    String? driverName,
    double depositPerUnit = 0.0,
    String? note,
    String? idempotencyKey,
    int? createdBy,
  }) async {
    if (customerId <= 0 || qtyOut <= 0) return false;
    try {
      await _db.execute('''
        INSERT INTO customer_pallet_ledger (
          customer_id, pallet_type, order_id, job_id, driver_id, driver_name,
          qty_out, qty_in, deposit_per_unit, note, idempotency_key, created_by
        ) VALUES (
          :customerId, :palletType, :orderId, :jobId, :driverId, :driverName,
          :qtyOut, 0, :depositPerUnit, :note, :idempotencyKey, :createdBy
        )
      ''', {
        'customerId': customerId,
        'palletType': palletType,
        'orderId': orderId,
        'jobId': jobId,
        'driverId': driverId,
        'driverName': driverName,
        'qtyOut': qtyOut,
        'depositPerUnit': depositPerUnit,
        'note': note,
        'idempotencyKey': idempotencyKey,
        'createdBy': createdBy,
      });
      return true;
    } catch (e) {
      debugPrint('⚠️ [PalletRepository] recordPalletOut failed: $e');
      return false;
    }
  }

  /// บันทึกการรับคืนพาเลทเปล่าจากลูกค้า (Pallet Return In)
  Future<bool> recordPalletReturn({
    required int customerId,
    String palletType = 'WOODEN_PALLET',
    required int qtyIn,
    int? orderId,
    String? jobId,
    int? driverId,
    String? driverName,
    double depositPerUnit = 0.0,
    String? note,
    String? idempotencyKey,
    int? createdBy,
  }) async {
    if (customerId <= 0 || qtyIn <= 0) return false;
    try {
      await _db.execute('''
        INSERT INTO customer_pallet_ledger (
          customer_id, pallet_type, order_id, job_id, driver_id, driver_name,
          qty_out, qty_in, deposit_per_unit, note, idempotency_key, created_by
        ) VALUES (
          :customerId, :palletType, :orderId, :jobId, :driverId, :driverName,
          0, :qtyIn, :depositPerUnit, :note, :idempotencyKey, :createdBy
        )
      ''', {
        'customerId': customerId,
        'palletType': palletType,
        'orderId': orderId,
        'jobId': jobId,
        'driverId': driverId,
        'driverName': driverName,
        'qtyIn': qtyIn,
        'depositPerUnit': depositPerUnit,
        'note': note,
        'idempotencyKey': idempotencyKey,
        'createdBy': createdBy,
      });
      return true;
    } catch (e) {
      debugPrint('⚠️ [PalletRepository] recordPalletReturn failed: $e');
      return false;
    }
  }

  /// ดึงประวัติการรับ-คืนพาเลทย้อนหลังของลูกค้ารายนี้
  Future<List<CustomerPalletLedgerEntry>> getCustomerPalletHistory(
    int customerId, {
    int limit = 20,
  }) async {
    if (customerId <= 0) return [];
    try {
      final results = await _db.query('''
        SELECT *
        FROM customer_pallet_ledger
        WHERE customer_id = :customerId
        ORDER BY id DESC
        LIMIT :limit
      ''', {
        'customerId': customerId,
        'limit': limit,
      });

      return results.map((row) => CustomerPalletLedgerEntry.fromJson(row)).toList();
    } catch (e) {
      debugPrint('⚠️ [PalletRepository] getCustomerPalletHistory failed: $e');
      return [];
    }
  }
}
