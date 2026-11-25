import 'package:flutter/foundation.dart';
import 'mysql_service.dart';
import 'settings_service.dart';

class TaxInvoiceRecord {
  final int? id;
  final String invoiceNumber;
  final int bookNumber;
  final int seqNumber;
  final int? orderId;
  final int? customerId;
  final String customerName;
  final String? customerTaxId;
  final String customerBranch;
  final String? customerAddress;
  final String? customerPhone;
  final double totalBeforeVat;
  final double vatAmount;
  final double grandTotal;
  final double vatRate;
  final String paperFormat;
  final String? cashierName;
  final String? remark;
  final String status;
  final bool isCancelled;
  final DateTime? createdAt;

  TaxInvoiceRecord({
    this.id,
    required this.invoiceNumber,
    required this.bookNumber,
    required this.seqNumber,
    this.orderId,
    this.customerId,
    required this.customerName,
    this.customerTaxId,
    this.customerBranch = 'สำนักงานใหญ่',
    this.customerAddress,
    this.customerPhone,
    required this.totalBeforeVat,
    required this.vatAmount,
    required this.grandTotal,
    this.vatRate = 7.0,
    this.paperFormat = 'a4',
    this.cashierName,
    this.remark,
    this.status = 'COMPLETED',
    this.isCancelled = false,
    this.createdAt,
  });

  factory TaxInvoiceRecord.fromRow(Map<String, dynamic> row) {
    return TaxInvoiceRecord(
      id: row['id'] as int?,
      invoiceNumber: row['invoice_number']?.toString() ?? '',
      bookNumber: int.tryParse(row['book_number']?.toString() ?? '5') ?? 5,
      seqNumber: int.tryParse(row['seq_number']?.toString() ?? '1') ?? 1,
      orderId: row['order_id'] as int?,
      customerId: row['customer_id'] as int?,
      customerName: row['customer_name']?.toString() ?? '',
      customerTaxId: row['customer_tax_id']?.toString(),
      customerBranch: row['customer_branch']?.toString() ?? 'สำนักงานใหญ่',
      customerAddress: row['customer_address']?.toString(),
      customerPhone: row['customer_phone']?.toString(),
      totalBeforeVat: double.tryParse(row['total_before_vat']?.toString() ?? '0') ?? 0.0,
      vatAmount: double.tryParse(row['vat_amount']?.toString() ?? '0') ?? 0.0,
      grandTotal: double.tryParse(row['grand_total']?.toString() ?? '0') ?? 0.0,
      vatRate: double.tryParse(row['vat_rate']?.toString() ?? '7.0') ?? 7.0,
      paperFormat: row['paper_format']?.toString() ?? 'a4',
      cashierName: row['cashier_name']?.toString(),
      remark: row['remark']?.toString(),
      status: row['status']?.toString() ?? 'COMPLETED',
      isCancelled: (row['is_cancelled'] == 1 || row['is_cancelled'] == true),
      createdAt: row['created_at'] != null ? DateTime.tryParse(row['created_at'].toString()) : null,
    );
  }
}

class TaxInvoiceService {
  static final TaxInvoiceService _instance = TaxInvoiceService._internal();
  factory TaxInvoiceService() => _instance;
  TaxInvoiceService._internal();

  final MySQLService _db = MySQLService();
  bool _tableInitialized = false;

  /// สร้างตาราง tax_invoices ใน MySQL หากยังไม่มี
  Future<void> ensureTableExists() async {
    if (_tableInitialized) return;
    try {
      if (!_db.isConnected()) await _db.connect();
      const sql = '''
        CREATE TABLE IF NOT EXISTS tax_invoices (
          id INT AUTO_INCREMENT PRIMARY KEY,
          invoice_number VARCHAR(50) NOT NULL UNIQUE,
          book_number INT NOT NULL DEFAULT 5,
          seq_number INT NOT NULL DEFAULT 0,
          order_id INT NULL,
          customer_id INT NULL,
          customer_name VARCHAR(255) NOT NULL,
          customer_tax_id VARCHAR(50) NULL,
          customer_branch VARCHAR(50) DEFAULT 'สำนักงานใหญ่',
          customer_address TEXT NULL,
          customer_phone VARCHAR(50) NULL,
          total_before_vat DECIMAL(12,2) NOT NULL,
          vat_amount DECIMAL(12,2) NOT NULL,
          grand_total DECIMAL(12,2) NOT NULL,
          vat_rate DECIMAL(5,2) DEFAULT 7.00,
          paper_format VARCHAR(10) DEFAULT 'a4',
          cashier_name VARCHAR(100) NULL,
          remark TEXT NULL,
          status VARCHAR(20) DEFAULT 'COMPLETED',
          is_cancelled TINYINT(1) DEFAULT 0,
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          INDEX idx_order_id (order_id),
          INDEX idx_invoice_number (invoice_number),
          INDEX idx_status (status)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
      ''';
      await _db.execute(sql);

      // ตรวจสอบและตั้งค่าเริ่มต้นหากยังไม่มีค่าใน system_settings (เริ่มที่เล่ม 5 ลำดับที่ 3 เพื่อให้ออกใบแรกเป็น 05-004)
      final settings = SettingsService();
      if (settings.getString('tax_invoice_book_number') == null) {
        await settings.set('tax_invoice_book_number', 5);
      }
      if (settings.getString('tax_invoice_seq_number') == null) {
        await settings.set('tax_invoice_seq_number', 3); // ใช้ 001-003 ไปแล้ว บิลแรกจะออก 05-004
      }
      if (settings.getString('tax_invoice_max_per_book') == null) {
        await settings.set('tax_invoice_max_per_book', 100);
      }

      _tableInitialized = true;
    } catch (e) {
      debugPrint('⚠️ [TaxInvoiceService] ensureTableExists error: $e');
    }
  }

  /// ดูเลขที่ใบกำกับภาษีถัดไปโดยยังไม่เพิ่มเลข (สำหรับแสดงบนหน้าจอ)
  Future<Map<String, dynamic>> peekNextInvoiceNumber() async {
    final settings = SettingsService();
    final int currentBook = settings.getInt('tax_invoice_book_number', defaultValue: 5);
    final int currentSeq = settings.getInt('tax_invoice_seq_number', defaultValue: 3);
    final int maxPerBook = settings.getInt('tax_invoice_max_per_book', defaultValue: 100);

    int nextBook = currentBook;
    int nextSeq = currentSeq + 1;
    if (nextSeq > maxPerBook) {
      nextBook = currentBook + 1;
      nextSeq = 1;
    }

    final formattedNumber = '${nextBook.toString().padLeft(2, '0')}-${nextSeq.toString().padLeft(3, '0')}';
    return {
      'invoiceNumber': formattedNumber,
      'bookNumber': nextBook,
      'seqNumber': nextSeq,
      'displayText': 'เล่มที่ ${nextBook.toString().padLeft(2, '0')} เลขที่ ${nextSeq.toString().padLeft(3, '0')}',
    };
  }

  /// ดึงและรันเลขที่ใบกำกับภาษีถัดไป พร้อมบันทึกเล่มและลำดับลง Settings แบบ Atomic Lock
  Future<Map<String, dynamic>> getNextInvoiceNumberAndIncrement() async {
    await ensureTableExists();
    if (!_db.isConnected()) await _db.connect();
    return await _db.runExclusiveTransaction(() async {
      await _db.execute('START TRANSACTION;');
      try {
        final result = await _allocateNextInvoiceNumberLocked();
        await _db.execute('COMMIT;');
        return result;
      } catch (e) {
        try {
          await _db.execute('ROLLBACK;');
        } catch (_) {}
        rethrow;
      }
    });
  }

  Future<Map<String, dynamic>> _allocateNextInvoiceNumberLocked() async {
    final settings = SettingsService();
    final settingRows = await _db.query(
      "SELECT setting_key, setting_value FROM system_settings WHERE setting_key IN ('tax_invoice_book_number', 'tax_invoice_seq_number', 'tax_invoice_max_per_book') FOR UPDATE",
    );
    int currentBook = settings.getInt('tax_invoice_book_number', defaultValue: 5);
    int currentSeq = settings.getInt('tax_invoice_seq_number', defaultValue: 3);
    int maxPerBook = settings.getInt('tax_invoice_max_per_book', defaultValue: 100);
    for (final row in settingRows) {
      final k = row['setting_key']?.toString();
      final v = int.tryParse(row['setting_value']?.toString() ?? '');
      if (v == null) continue;
      if (k == 'tax_invoice_book_number') currentBook = v;
      if (k == 'tax_invoice_seq_number') currentSeq = v;
      if (k == 'tax_invoice_max_per_book') maxPerBook = v;
    }

    int nextBook = currentBook;
    int nextSeq = currentSeq + 1;
    if (nextSeq > maxPerBook) {
      nextBook = currentBook + 1;
      nextSeq = 1;
    }

    // ตรวจสอบเลขสูงสุดจริงใน tax_invoices เพื่อกันเลขซ้ำข้ามเครื่อง
    final maxRow = await _db.query(
      "SELECT book_number, seq_number FROM tax_invoices WHERE status = 'COMPLETED' AND is_cancelled = 0 ORDER BY book_number DESC, seq_number DESC LIMIT 1 FOR UPDATE",
    );
    if (maxRow.isNotEmpty) {
      final dbBook = int.tryParse(maxRow.first['book_number']?.toString() ?? '0') ?? 0;
      final dbSeq = int.tryParse(maxRow.first['seq_number']?.toString() ?? '0') ?? 0;
      if (dbBook > nextBook || (dbBook == nextBook && dbSeq >= nextSeq)) {
        nextBook = dbBook;
        nextSeq = dbSeq + 1;
        if (nextSeq > maxPerBook) {
          nextBook = dbBook + 1;
          nextSeq = 1;
        }
      }
    }

    final formattedNumber = '${nextBook.toString().padLeft(2, '0')}-${nextSeq.toString().padLeft(3, '0')}';

    await settings.set('tax_invoice_book_number', nextBook);
    await settings.set('tax_invoice_seq_number', nextSeq);

    return {
      'invoiceNumber': formattedNumber,
      'bookNumber': nextBook,
      'seqNumber': nextSeq,
    };
  }

  /// ตรวจสอบว่าออเดอร์นี้เคยออกใบกำกับภาษีไปแล้วหรือไม่
  Future<TaxInvoiceRecord?> getTaxInvoiceByOrderId(int orderId) async {
    try {
      await ensureTableExists();
      if (!_db.isConnected()) await _db.connect();
      final rows = await _db.query(
        'SELECT * FROM tax_invoices WHERE order_id = :oid AND is_cancelled = 0 LIMIT 1',
        {'oid': orderId},
      );
      if (rows.isNotEmpty) {
        return TaxInvoiceRecord.fromRow(rows.first);
      }
    } catch (e) {
      debugPrint('⚠️ [TaxInvoiceService] getTaxInvoiceByOrderId error: $e');
    }
    return null;
  }

  /// บันทึกประวัติใบกำกับภาษีเต็มรูปลงตาราง tax_invoices
  Future<TaxInvoiceRecord> recordTaxInvoice({
    required String invoiceNumber,
    required int bookNumber,
    required int seqNumber,
    int? orderId,
    int? customerId,
    required String customerName,
    String? customerTaxId,
    String customerBranch = 'สำนักงานใหญ่',
    String? customerAddress,
    String? customerPhone,
    required double totalBeforeVat,
    required double vatAmount,
    required double grandTotal,
    double vatRate = 7.0,
    String paperFormat = 'a4',
    String? cashierName,
    String? remark,
    String status = 'COMPLETED',
  }) async {
    await ensureTableExists();
    if (!_db.isConnected()) await _db.connect();

    const sql = '''
      INSERT INTO tax_invoices (
        invoice_number, book_number, seq_number, order_id, customer_id,
        customer_name, customer_tax_id, customer_branch, customer_address, customer_phone,
        total_before_vat, vat_amount, grand_total, vat_rate, paper_format,
        cashier_name, remark, status, created_at
      ) VALUES (
        :inv_num, :book_num, :seq_num, :order_id, :cust_id,
        :cust_name, :cust_tax_id, :cust_branch, :cust_addr, :cust_phone,
        :total_before, :vat_amt, :grand, :vat_rate, :paper_fmt,
        :cashier, :remark, :status, NOW()
      );
    ''';

    await _db.execute(sql, {
      'inv_num': invoiceNumber,
      'book_num': bookNumber,
      'seq_num': seqNumber,
      'order_id': orderId,
      'cust_id': (customerId != null && customerId > 0) ? customerId : null,
      'cust_name': customerName,
      'cust_tax_id': customerTaxId,
      'cust_branch': customerBranch,
      'cust_addr': customerAddress,
      'cust_phone': customerPhone,
      'total_before': totalBeforeVat,
      'vat_amt': vatAmount,
      'grand': grandTotal,
      'vat_rate': vatRate,
      'paper_fmt': paperFormat,
      'cashier': cashierName,
      'remark': remark,
      'status': status,
    });

    return TaxInvoiceRecord(
      invoiceNumber: invoiceNumber,
      bookNumber: bookNumber,
      seqNumber: seqNumber,
      orderId: orderId,
      customerId: customerId,
      customerName: customerName,
      customerTaxId: customerTaxId,
      customerBranch: customerBranch,
      customerAddress: customerAddress,
      customerPhone: customerPhone,
      totalBeforeVat: totalBeforeVat,
      vatAmount: vatAmount,
      grandTotal: grandTotal,
      vatRate: vatRate,
      paperFormat: paperFormat,
      cashierName: cashierName,
      remark: remark,
      status: status,
      createdAt: DateTime.now(),
    );
  }

  /// บันทึกคำขอออกใบกำกับภาษี (สำหรับพนักงานที่ยังไม่มีสิทธิ์พิมพ์เอง)
  Future<TaxInvoiceRecord> recordPendingTaxInvoice({
    required int orderId,
    int? customerId,
    required String customerName,
    String? customerTaxId,
    String customerBranch = 'สำนักงานใหญ่',
    String? customerAddress,
    String? customerPhone,
    required double totalBeforeVat,
    required double vatAmount,
    required double grandTotal,
    double vatRate = 7.0,
    String paperFormat = 'a4',
    String? cashierName,
    String? remark,
  }) async {
    final tempNumber = 'PENDING-$orderId-${DateTime.now().millisecondsSinceEpoch % 10000}';
    return recordTaxInvoice(
      invoiceNumber: tempNumber,
      bookNumber: 0,
      seqNumber: 0,
      orderId: orderId,
      customerId: customerId,
      customerName: customerName,
      customerTaxId: customerTaxId,
      customerBranch: customerBranch,
      customerAddress: customerAddress,
      customerPhone: customerPhone,
      totalBeforeVat: totalBeforeVat,
      vatAmount: vatAmount,
      grandTotal: grandTotal,
      vatRate: vatRate,
      paperFormat: paperFormat,
      cashierName: cashierName,
      remark: remark,
      status: 'PENDING',
    );
  }

  /// ดึงรายการคำขอใบกำกับภาษีที่รออนุมัติพิมพ์ (PENDING)
  Future<List<TaxInvoiceRecord>> getPendingTaxInvoices() async {
    try {
      await ensureTableExists();
      if (!_db.isConnected()) await _db.connect();
      final rows = await _db.query(
        "SELECT * FROM tax_invoices WHERE status = 'PENDING' AND is_cancelled = 0 ORDER BY created_at DESC",
      );
      return rows.map((r) => TaxInvoiceRecord.fromRow(r)).toList();
    } catch (e) {
      debugPrint('⚠️ [TaxInvoiceService] getPendingTaxInvoices error: $e');
      return [];
    }
  }

  /// อนุมัติและรันเลขที่จริงให้บิลสถานะ PENDING แบบ Atomic Transaction
  Future<TaxInvoiceRecord?> approvePendingTaxInvoice(int taxInvoiceId) async {
    try {
      await ensureTableExists();
      if (!_db.isConnected()) await _db.connect();
      return await _db.runExclusiveTransaction(() async {
        await _db.execute('START TRANSACTION;');
        try {
          final rows = await _db.query(
            'SELECT * FROM tax_invoices WHERE id = :id AND status = "PENDING" FOR UPDATE',
            {'id': taxInvoiceId},
          );
          if (rows.isEmpty) {
            await _db.execute('ROLLBACK;');
            return null;
          }

          final nextSeqData = await _allocateNextInvoiceNumberLocked();
          final officialInvoiceNum = nextSeqData['invoiceNumber'] as String;
          final bookNum = nextSeqData['bookNumber'] as int;
          final seqNum = nextSeqData['seqNumber'] as int;

          await _db.execute('''
            UPDATE tax_invoices
            SET 
              invoice_number = :inv_num,
              book_number = :book_num,
              seq_number = :seq_num,
              status = 'COMPLETED'
            WHERE id = :id
          ''', {
            'inv_num': officialInvoiceNum,
            'book_num': bookNum,
            'seq_num': seqNum,
            'id': taxInvoiceId,
          });

          final updatedRows = await _db.query(
            'SELECT * FROM tax_invoices WHERE id = :id LIMIT 1',
            {'id': taxInvoiceId},
          );
          await _db.execute('COMMIT;');
          return TaxInvoiceRecord.fromRow(updatedRows.first);
        } catch (e) {
          try {
            await _db.execute('ROLLBACK;');
          } catch (_) {}
          rethrow;
        }
      });
    } catch (e) {
      debugPrint('❌ [TaxInvoiceService] approvePendingTaxInvoice error: $e');
      return null;
    }
  }

  /// ยกเลิกคำขอหรือใบกำกับภาษี
  Future<bool> cancelTaxInvoice(int taxInvoiceId) async {
    try {
      await ensureTableExists();
      if (!_db.isConnected()) await _db.connect();
      await _db.execute(
        'UPDATE tax_invoices SET is_cancelled = 1, status = "CANCELLED" WHERE id = :id',
        {'id': taxInvoiceId},
      );
      return true;
    } catch (e) {
      debugPrint('❌ [TaxInvoiceService] cancelTaxInvoice error: $e');
      return false;
    }
  }

  /// อัปเดตข้อมูลภาษีลูกค้าลงตาราง customer เพื่อจดจำไว้ใช้ในครั้งถัดไป
  Future<void> updateCustomerTaxInfo({
    required int customerId,
    required String name,
    required String taxId,
    required String address,
    String? phone,
  }) async {
    if (customerId <= 0) return;
    try {
      if (!_db.isConnected()) await _db.connect();
      await _db.execute('''
        UPDATE customer 
        SET 
          taxId = :taxId,
          address = :address,
          firstName = :name,
          phone = COALESCE(:phone, phone)
        WHERE id = :id
      ''', {
        'id': customerId,
        'taxId': taxId,
        'address': address,
        'name': name,
        'phone': phone,
      });
      debugPrint('✅ [TaxInvoiceService] Updated tax info for customer #$customerId');
    } catch (e) {
      debugPrint('⚠️ [TaxInvoiceService] updateCustomerTaxInfo error: $e');
    }
  }
}

