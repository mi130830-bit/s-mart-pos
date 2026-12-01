import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'mysql_service.dart';
import 'sales/payment_totals_service.dart';

/// Manages persistent per-order customer signatures captured from ESP32 or S-Link
/// and provides consistent credit-sale detection across tax invoice printing flows.
class OrderSignatureService {
  static final OrderSignatureService _instance = OrderSignatureService._internal();
  factory OrderSignatureService() => _instance;
  OrderSignatureService._internal();

  final MySQLService _db = MySQLService();
  final Set<String> _ensuredDatabases = <String>{};

  Future<void> ensureTableExists() async {
    try {
      if (!_db.isConnected()) await _db.connect();
      if (!_db.isConnected()) return;

      final dbRows = await _db.query('SELECT DATABASE() AS dbName');
      final dbName = dbRows.isNotEmpty
          ? (dbRows.first['dbName']?.toString() ?? '')
          : '';
      if (dbName.isNotEmpty && _ensuredDatabases.contains(dbName)) return;

      await _db.execute('''
        CREATE TABLE IF NOT EXISTS order_signatures (
          orderId INT PRIMARY KEY,
          signatureBase64 MEDIUMTEXT NOT NULL,
          source VARCHAR(32) NOT NULL DEFAULT 'ESP32',
          signerName VARCHAR(255) NULL,
          signedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
      ''');

      if (dbName.isNotEmpty) {
        _ensuredDatabases.add(dbName);
      }
    } catch (e) {
      debugPrint('⚠️ [OrderSignatureService] ensureTableExists error: $e');
    }
  }

  /// Persists a customer signature (BMP from ESP32 or PNG from S-Link) against [orderId].
  Future<void> saveOrderSignature({
    required int orderId,
    required Uint8List signatureBytes,
    String source = 'ESP32',
    String? signerName,
  }) async {
    if (orderId <= 0 || signatureBytes.isEmpty) return;
    try {
      await ensureTableExists();
      if (!_db.isConnected()) return;

      final b64 = base64Encode(signatureBytes);
      await _db.execute('''
        INSERT INTO order_signatures (orderId, signatureBase64, source, signerName, signedAt)
        VALUES (:orderId, :sig, :source, :signerName, NOW())
        ON DUPLICATE KEY UPDATE
          signatureBase64 = VALUES(signatureBase64),
          source = VALUES(source),
          signerName = COALESCE(VALUES(signerName), signerName),
          signedAt = NOW()
      ''', {
        'orderId': orderId,
        'sig': b64,
        'source': source,
        'signerName': (signerName != null && signerName.trim().isNotEmpty)
            ? signerName.trim()
            : null,
      });
    } catch (e) {
      debugPrint('⚠️ [OrderSignatureService] saveOrderSignature error: $e');
    }
  }

  /// Loads the saved customer signature bytes for [orderId], or null if none stored.
  Future<Uint8List?> getOrderSignature(int orderId) async {
    if (orderId <= 0) return null;
    try {
      await ensureTableExists();
      if (!_db.isConnected()) return null;

      final rows = await _db.query(
        'SELECT signatureBase64 FROM order_signatures WHERE orderId = :orderId LIMIT 1',
        {'orderId': orderId},
      );
      if (rows.isEmpty) return null;

      final raw = rows.first['signatureBase64']?.toString().trim() ?? '';
      if (raw.isEmpty) return null;
      final cleanB64 = raw.contains(',') ? raw.split(',').last : raw;
      final decoded = base64Decode(cleanB64);
      return decoded.isEmpty ? null : decoded;
    } catch (e) {
      debugPrint('⚠️ [OrderSignatureService] getOrderSignature error: $e');
      return null;
    }
  }

  /// Determines whether [orderId] is a credit sale (for Delivery/Tax Invoice header selection).
  Future<bool> isOrderCreditSale(
    int orderId, {
    Map<String, dynamic>? orderRow,
  }) async {
    if (orderRow != null) {
      final pm = orderRow['paymentMethod']?.toString() ?? '';
      if (PaymentTotalsService.isCreditMethod(pm)) return true;
      final grandTotal = double.tryParse(orderRow['grandTotal']?.toString() ?? '');
      final received = double.tryParse(orderRow['received']?.toString() ?? '');
      if (grandTotal != null &&
          received != null &&
          grandTotal > 0 &&
          (grandTotal - received) > 0.01) {
        return true;
      }
    }
    if (orderId <= 0) return false;

    try {
      if (!_db.isConnected()) await _db.connect();
      if (!_db.isConnected()) return false;

      final payRows = await _db.query(
        'SELECT method, amount FROM orderpayment WHERE orderId = :orderId',
        {'orderId': orderId},
      );
      for (final row in payRows) {
        if (PaymentTotalsService.isCreditMethod(row['method']?.toString() ?? '')) {
          return true;
        }
      }

      if (orderRow == null) {
        final ordRows = await _db.query(
          'SELECT paymentMethod, grandTotal, received FROM `order` WHERE id = :orderId LIMIT 1',
          {'orderId': orderId},
        );
        if (ordRows.isNotEmpty) {
          final row = ordRows.first;
          if (PaymentTotalsService.isCreditMethod(
              row['paymentMethod']?.toString() ?? '')) {
            return true;
          }
          final gt = double.tryParse(row['grandTotal']?.toString() ?? '') ?? 0.0;
          final rec = double.tryParse(row['received']?.toString() ?? '') ?? 0.0;
          if (gt > 0 && (gt - rec) > 0.01) return true;
        }
      }
    } catch (e) {
      debugPrint('⚠️ [OrderSignatureService] isOrderCreditSale error: $e');
    }
    return false;
  }
}
