import 'dart:async';
import 'package:mysql_client_plus/mysql_client_plus.dart';

import 'mysql/mysql_connection_pool.dart';
import 'mysql/mysql_query_executor.dart';
import 'logger_service.dart';

class MySQLService {
  // ---------------------------------------------------------
  // ✅ Singleton Pattern
  // ---------------------------------------------------------
  static final MySQLService _instance = MySQLService._internal();

  factory MySQLService() {
    return _instance;
  }

  MySQLService._internal();
  // ---------------------------------------------------------

  final MySQLConnectionManager _pool = MySQLConnectionManager();
  final MySqlQueryExecutor _executor = MySqlQueryExecutor();

  /// Exposes the active connection instance for any custom direct integrations.
  MySQLConnection? get connection => _pool.connection;

  // 0. ตรวจสอบว่ามีการตั้งค่า DB หรือยัง
  Future<Map<String, String?>> getConfig() => _pool.getConfig();

  // 0. ตรวจสอบว่ามีการตั้งค่า DB หรือยัง
  Future<bool> hasConfig() => _pool.hasConfig();

  // 1. เชื่อมต่อฐานข้อมูล
  Future<void> connect() => _pool.connect();

  // ทดสอบการเชื่อมต่อ (สำหรับหน้า UI Settings)
  // คืนค่าเป็น String? (null = สำเร็จ, String = Error Message)
  Future<String?> testConnection({
    required String host,
    required int port,
    required String user,
    required String pass,
    required String db,
  }) =>
      _pool.testConnection(
        host: host,
        port: port,
        user: user,
        pass: pass,
        db: db,
      );

  // บันทึกการตั้งค่า
  Future<void> saveConfig({
    required String host,
    required int port,
    required String user,
    required String pass,
    required String db,
    String? machineName,
  }) =>
      _pool.saveConfig(
        host: host,
        port: port,
        user: user,
        pass: pass,
        db: db,
        machineName: machineName,
      );

  // 2. ตรวจสอบสถานะ
  bool isConnected() => _pool.isConnected();

  // 4. Execute (สำหรับ INSERT, UPDATE, DELETE)
  Future<IResultSet> execute(String sql, [Map<String, dynamic>? params]) =>
      _executor.execute(sql, params);
  // 3. Query (สำหรับ SELECT)
  Future<List<Map<String, dynamic>>> query(String sql,
          [Map<String, dynamic>? params]) =>
      _executor.query(sql, params);

  /// Runs one atomic unit on the singleton connection without allowing another
  /// app zone to issue SQL between START TRANSACTION and COMMIT/ROLLBACK.
  Future<T> runExclusiveTransaction<T>(Future<T> Function() action) async {
    if (!isConnected()) await connect();
    if (!isConnected()) throw StateError('Database connection failed');
    return _executor.runExclusiveTransaction(action);
  }

  Future<void> ensureOrderIdempotencySchema() async {
    const table = '`order`';
    await ensureColumn('order', 'idempotencyKey', 'VARCHAR(64) NULL');
    await ensureColumn('order', 'idempotencyPayloadHash', 'CHAR(64) NULL');
    final duplicates = await query('''
      SELECT idempotencyKey FROM $table
      WHERE idempotencyKey IS NOT NULL AND idempotencyKey <> ''
      GROUP BY idempotencyKey HAVING COUNT(*) > 1 LIMIT 1
    ''');
    if (duplicates.isNotEmpty) {
      throw StateError(
          'Cannot add order idempotency unique key: existing duplicate key ${duplicates.first['idempotencyKey']}');
    }
    final existing = await query('''
      SELECT COUNT(*) AS count FROM information_schema.statistics
      WHERE table_schema = DATABASE() AND table_name = 'order'
        AND index_name = 'idx_order_idempotency'
    ''');
    final indexCount = existing.isEmpty
        ? 0
        : int.tryParse(existing.first['count']?.toString() ?? '0') ?? 0;
    if (indexCount == 0) {
      await execute(
          'ALTER TABLE $table ADD UNIQUE KEY idx_order_idempotency (idempotencyKey)');
    }
  }

  // Database Initialization Methods
  Future<void> initHeldBillsTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS held_bills (
        id INT AUTO_INCREMENT PRIMARY KEY,
        customerId INT NULL,
        itemsJson LONGTEXT NOT NULL, 
        note TEXT,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initOrderPaymentTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS order_payment (
        id INT AUTO_INCREMENT PRIMARY KEY,
        orderId INT NOT NULL,
        paymentMethod VARCHAR(50) NOT NULL,
        amount DECIMAL(10,2) NOT NULL,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        INDEX(orderId)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initDebtPaymentReceiptTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS debt_payment_receipt (
        id INT AUTO_INCREMENT PRIMARY KEY,
        receiptNo VARCHAR(50) NOT NULL UNIQUE,
        customerId INT NOT NULL,
        amountDue DECIMAL(15,2) NOT NULL,
        cashAmount DECIMAL(15,2) DEFAULT 0.00,
        transferAmount DECIMAL(15,2) DEFAULT 0.00,
        changeAmount DECIMAL(15,2) DEFAULT 0.00,
        netCash DECIMAL(15,2) DEFAULT 0.00,
        totalPaid DECIMAL(15,2) NOT NULL,
        paymentMethod VARCHAR(20) NOT NULL,
        shiftId INT NULL,
        receivedBy INT NOT NULL DEFAULT 1,
        status VARCHAR(20) DEFAULT 'COMPLETED',
        idempotencyKey VARCHAR(100) NULL UNIQUE,
        note TEXT NULL,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        INDEX(customerId),
        INDEX(createdAt),
        INDEX(status)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initProductBarcodeTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS product_barcode (
        id INT AUTO_INCREMENT PRIMARY KEY,
        productId INT NOT NULL,
        barcode VARCHAR(100) NOT NULL,
        unitName VARCHAR(50) NOT NULL,
        price DECIMAL(10,2) NOT NULL,
        quantity DECIMAL(10,2) NOT NULL, 
        INDEX(productId),
        INDEX(barcode)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initActivityLogTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS activity_log (
        id INT AUTO_INCREMENT PRIMARY KEY,
        userId INT NULL,
        branchId INT DEFAULT 1,
        action VARCHAR(100) NOT NULL,
        details TEXT,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        INDEX(userId),
        INDEX(branchId)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initShopWorkLogTables() async {
    const sqlLogs = '''
      CREATE TABLE IF NOT EXISTS shop_work_logs (
        id INT AUTO_INCREMENT PRIMARY KEY,
        sync_id VARCHAR(100) NOT NULL UNIQUE,
        deliverer_id VARCHAR(100) NOT NULL,
        log_type VARCHAR(32) NOT NULL DEFAULT 'stock_check',
        logged_at DATETIME NOT NULL,
        created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
        INDEX(deliverer_id),
        INDEX(logged_at)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sqlLogs);

    const sqlItems = '''
      CREATE TABLE IF NOT EXISTS shop_work_log_items (
        id INT AUTO_INCREMENT PRIMARY KEY,
        log_sync_id VARCHAR(100) NOT NULL,
        description VARCHAR(255) NOT NULL,
        quantity DECIMAL(10,2) NOT NULL DEFAULT 1.0,
        unit VARCHAR(50) NOT NULL DEFAULT 'ครั้ง',
        INDEX(log_sync_id),
        FOREIGN KEY (log_sync_id) REFERENCES shop_work_logs(sync_id) ON DELETE CASCADE
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sqlItems);
  }

  Future<void> initPosCommandsTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS pos_commands (
        id VARCHAR(50) PRIMARY KEY,
        command VARCHAR(100) NOT NULL,
        payload JSON NULL,
        status ENUM('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED') DEFAULT 'PENDING',
        target_device_id VARCHAR(100) NULL,
        result_message TEXT NULL,
        created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
        claimed_at DATETIME NULL,
        executed_at DATETIME NULL,
        INDEX(status),
        INDEX(target_device_id)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
  }

  Future<void> initPurchaseOrderTables() async {
    const sqlHeader = '''
      CREATE TABLE IF NOT EXISTS purchase_order (
        id INT AUTO_INCREMENT PRIMARY KEY,
        documentNo VARCHAR(100) NULL,
        supplierId INT NOT NULL,
        branchId INT NOT NULL DEFAULT 1,
        totalAmount DECIMAL(10,2) NOT NULL DEFAULT 0.0,
        status ENUM('DRAFT', 'ORDERED', 'RECEIVED', 'CANCELLED', 'PARTIAL') DEFAULT 'DRAFT',
        userId INT NULL,
        note TEXT,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        updatedAt DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        isPaid TINYINT(1) DEFAULT 0,
        paidAt DATETIME NULL,
        idempotencyKey VARCHAR(64) NULL,
        idempotencyPayloadHash CHAR(64) NULL,
        INDEX(supplierId),
        INDEX(branchId),
        INDEX(status),
        INDEX(documentNo),
        INDEX(isPaid),
        INDEX(paidAt),
        UNIQUE KEY idx_purchase_order_idempotency (idempotencyKey)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sqlHeader);

    const sqlItems = '''
      CREATE TABLE IF NOT EXISTS purchase_order_item (
        id INT AUTO_INCREMENT PRIMARY KEY,
        poId INT NOT NULL,
        productId INT NOT NULL DEFAULT 0,
        productName VARCHAR(255) NOT NULL,
        quantity DECIMAL(10,2) NOT NULL,
        receivedQuantity DECIMAL(15,2) DEFAULT 0.00,
        costPrice DECIMAL(10,2) NOT NULL,
        retailPrice DECIMAL(15,4) NOT NULL DEFAULT 0.00,
        total DECIMAL(10,2) NOT NULL,
        INDEX(poId),
        INDEX(productId)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sqlItems);
  }

  Future<void> ensurePurchaseOrderColumns() async {
    try {
      const checkSql = '''
        SELECT COUNT(*) as count 
        FROM information_schema.columns 
        WHERE table_schema = DATABASE() 
        AND table_name = 'purchase_order' 
        AND column_name = 'documentNo'
      ''';
      final res = await query(checkSql);
      if (res.isNotEmpty &&
          (int.tryParse(res.first['count'].toString()) ?? 0) == 0) {
        await execute(
            'ALTER TABLE purchase_order ADD COLUMN documentNo VARCHAR(100) NULL AFTER id;');
      }

      // Check for vatType
      final checkVat = await query('''
        SELECT COUNT(*) as count 
        FROM information_schema.columns 
        WHERE table_schema = DATABASE() 
        AND table_name = 'purchase_order' 
        AND column_name = 'vatType'
      ''');
      if (checkVat.isNotEmpty &&
          (int.tryParse(checkVat.first['count'].toString()) ?? 0) == 0) {
        await execute(
            "ALTER TABLE purchase_order ADD COLUMN vatType INT DEFAULT 0 COMMENT '0=Included, 1=Excluded, 2=NoVAT';");
      }

      // Check for isPaid
      final checkPaid = await query('''
        SELECT COUNT(*) as count 
        FROM information_schema.columns 
        WHERE table_schema = DATABASE() 
        AND table_name = 'purchase_order' 
        AND column_name = 'isPaid'
      ''');
      if (checkPaid.isNotEmpty &&
          (int.tryParse(checkPaid.first['count'].toString()) ?? 0) == 0) {
        await execute(
            "ALTER TABLE purchase_order ADD COLUMN isPaid TINYINT(1) DEFAULT 0 AFTER vatType;");
        await execute("ALTER TABLE purchase_order ADD INDEX (isPaid);");
      }

      // Check for paidAt
      await ensureColumn('purchase_order', 'paidAt', 'DATETIME NULL');
      final checkPaidAtIndex = await query('''
        SELECT COUNT(*) AS count FROM information_schema.statistics
        WHERE table_schema = DATABASE() AND table_name = 'purchase_order'
          AND index_name = 'idx_purchase_order_paid_at'
      ''');
      final paidAtIndexCount = checkPaidAtIndex.isEmpty
          ? 0
          : int.tryParse(checkPaidAtIndex.first['count']?.toString() ?? '0') ?? 0;
      if (paidAtIndexCount == 0) {
        try {
          await execute(
              'ALTER TABLE purchase_order ADD INDEX idx_purchase_order_paid_at (paidAt);');
        } catch (_) {}
      }
      try {
        await execute('''
          UPDATE purchase_order 
          SET paidAt = createdAt 
          WHERE isPaid = 1 AND paidAt IS NULL;
        ''');
      } catch (_) {}
      await ensureColumn(
          'purchase_order', 'idempotencyKey', 'VARCHAR(64) NULL');
      await ensureColumn(
          'purchase_order', 'idempotencyPayloadHash', 'CHAR(64) NULL');
      // Ensure Credit & Payment Tracking Columns
      await ensureColumn('purchase_order', 'creditDays', 'INT DEFAULT 0');
      await ensureColumn('purchase_order', 'dueDate', 'DATETIME NULL');
      await ensureColumn('purchase_order', 'paymentMethod', "VARCHAR(50) DEFAULT 'BANK_TRANSFER'");
      await ensureColumn('purchase_order', 'paymentBank', 'VARCHAR(100) NULL');
      await ensureColumn('purchase_order', 'slipImageUrl', 'TEXT NULL');
      await ensureColumn('purchase_order', 'paymentNote', 'VARCHAR(255) NULL');
      // Ensure Tax Invoice & VAT Tracking Columns for PP.30
      await ensureColumn('purchase_order', 'supplierInvoiceNo', 'VARCHAR(100) NULL');
      await ensureColumn('purchase_order', 'tax_invoice_date', 'DATE NULL');
      await ensureColumn('purchase_order', 'vat_base_amount', 'DECIMAL(15,2) NULL');
      await ensureColumn('purchase_order', 'vat_amount', 'DECIMAL(15,2) NULL');
      await ensureColumn('purchase_order', 'is_disallowed_vat', 'TINYINT(1) NOT NULL DEFAULT 0');
      await ensureColumn('purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
      await ensurePurchaseOrderReceiptOperationSchema();
      final poDuplicates = await query('''
        SELECT idempotencyKey FROM purchase_order
        WHERE idempotencyKey IS NOT NULL AND idempotencyKey <> ''
        GROUP BY idempotencyKey HAVING COUNT(*) > 1 LIMIT 1
      ''');
      if (poDuplicates.isNotEmpty) {
        throw StateError(
            'Cannot add purchase-order idempotency unique key: existing duplicate key ${poDuplicates.first['idempotencyKey']}');
      }
      final poIndex = await query('''
        SELECT COUNT(*) AS count FROM information_schema.statistics
        WHERE table_schema = DATABASE() AND table_name = 'purchase_order'
          AND index_name = 'idx_purchase_order_idempotency'
      ''');
      final poIndexCount = poIndex.isEmpty
          ? 0
          : int.tryParse(poIndex.first['count']?.toString() ?? '0') ?? 0;
      if (poIndexCount == 0) {
        await execute(
            'ALTER TABLE purchase_order ADD UNIQUE KEY idx_purchase_order_idempotency (idempotencyKey)');
      }
      await ensureColumn('supplier', 'systemKey', 'VARCHAR(64) NULL');
      try {
        await execute(
            'ALTER TABLE supplier ADD UNIQUE KEY idx_supplier_system_key (systemKey)');
      } catch (_) {
        // Existing installations may already have the key.
      }
    } catch (e) {
      LoggerService.error(
          'MySQLService', 'Error ensuring purchase_order columns', e);
    }
  }

  /// Stores one immutable receipt operation per PO action.  This is separate
  /// from the PO-create idempotency key because a single PO can be received in
  /// several legitimate partial deliveries.
  Future<void> ensurePurchaseOrderReceiptOperationSchema() async {
    await execute('''
      CREATE TABLE IF NOT EXISTS purchase_order_receipt_operation (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        poId INT NOT NULL,
        operationKey VARCHAR(64) NOT NULL,
        payloadHash CHAR(64) NOT NULL,
        receiptMode ENUM('FULL', 'PARTIAL', 'CLOSE') NOT NULL,
        status ENUM('COMPLETED') NOT NULL DEFAULT 'COMPLETED',
        createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        completedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE KEY idx_po_receipt_operation_key (operationKey),
        INDEX idx_po_receipt_operation_po (poId)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''');
    // Existing installs had an enum without CLOSE. Avoid a needless ALTER on
    // every startup because DDL takes a table lock and implicitly commits.
    final modeColumn = await query('''
      SELECT COLUMN_TYPE AS columnType
      FROM information_schema.columns
      WHERE table_schema = DATABASE()
        AND table_name = 'purchase_order_receipt_operation'
        AND column_name = 'receiptMode'
      LIMIT 1
    ''');
    final columnType = modeColumn.isEmpty
        ? ''
        : modeColumn.first['columnType']?.toString().toUpperCase() ?? '';
    if (!columnType.contains("'CLOSE'")) {
      await execute('''
        ALTER TABLE purchase_order_receipt_operation
        MODIFY receiptMode ENUM('FULL', 'PARTIAL', 'CLOSE') NOT NULL
      ''');
    }
    await ensurePurchaseOrderAuditSchema();
  }

  /// Stores monthly PP.30 tax-credit carry-forward and filing metadata.
  Future<void> ensurePp30MonthlyLedgerSchema() async {
    await execute('''
      CREATE TABLE IF NOT EXISTS pp30_monthly_ledger (
        ym CHAR(7) NOT NULL PRIMARY KEY,
        opening_credit_vat DECIMAL(15,2) NOT NULL DEFAULT 0.00,
        manual_sales_adj_vat DECIMAL(15,2) NOT NULL DEFAULT 0.00,
        manual_purchase_adj_vat DECIMAL(15,2) NOT NULL DEFAULT 0.00,
        filing_status VARCHAR(20) NOT NULL DEFAULT 'DRAFT',
        filed_at DATE NULL,
        note TEXT NULL,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
    ''');
  }

  /// Append-only evidence for PO lifecycle changes. Payload is stored as JSON
  /// text so historical quantities remain inspectable after a PO is closed.
  Future<void> ensurePurchaseOrderAuditSchema() async {
    await execute('''
      CREATE TABLE IF NOT EXISTS purchase_order_audit_log (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        poId INT NOT NULL,
        eventType VARCHAR(48) NOT NULL,
        operationKey VARCHAR(64) NULL,
        payloadJson LONGTEXT NOT NULL,
        createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_purchase_order_audit_po (poId),
        INDEX idx_purchase_order_audit_operation (operationKey)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci
    ''');
  }

  Future<void> ensureBranchColumns() async {
    final tables = ['order', 'product', 'stockledger', 'customer', 'expense'];
    for (var table in tables) {
      await ensureColumn(table, 'branchId', 'INT DEFAULT 1');
    }
  }

  /// Utility to safely add a column without triggering 1060 MySQL errors in logs
  Future<void> ensureColumn(
      String table, String columnName, String columnType) async {
    try {
      final safeTable = table == 'order' ? '`order`' : table;
      final checkSql = "SHOW COLUMNS FROM $safeTable LIKE '$columnName'";
      final res = await query(checkSql);
      if (res.isEmpty) {
        await execute(
            'ALTER TABLE $safeTable ADD COLUMN $columnName $columnType');
        LoggerService.info(
            'MySQLService', 'Added column: $columnName to $safeTable');
      }
    } catch (e) {
      LoggerService.warning(
          'MySQLService', 'Failed to ensure column $columnName in $table: $e');
    }
  }

  Future<void> initUserPermissionTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS user_permission (
        id INT AUTO_INCREMENT PRIMARY KEY,
        userId INT NOT NULL,
        permissionKey VARCHAR(100) NOT NULL,
        isAllowed TINYINT(1) DEFAULT 0,
        INDEX(userId),
        UNIQUE KEY idx_user_perm (userId, permissionKey)
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);
    await ensureUserPermissionUniqueKey(); // ✅ Ensure key exists for old DBs
  }

  Future<void> ensureUserPermissionUniqueKey() async {
    try {
      // Check if index exists
      final checkSql = '''
        SELECT COUNT(1) IndexIsThere FROM INFORMATION_SCHEMA.STATISTICS
        WHERE table_schema=DATABASE() AND table_name='user_permission' AND index_name='idx_user_perm';
      ''';
      final res = await query(checkSql);
      final count = int.tryParse(res.first['IndexIsThere'].toString()) ?? 0;

      if (count == 0) {
        LoggerService.info(
            'MySQLService', 'Adding missing UNIQUE KEY to user_permission...');
        // ลบ row ที่ซ้ำกันออกก่อน (เก็บแค่ id ต่ำสุดของแต่ละ userId+permissionKey)
        await execute('''
          DELETE t1 FROM user_permission t1
          INNER JOIN user_permission t2
          WHERE t1.id > t2.id
            AND t1.userId = t2.userId
            AND t1.permissionKey = t2.permissionKey
        ''');
        // แล้วค่อย ADD UNIQUE KEY (ใช้ได้ใน MySQL 5.7.4+ ทุกเวอร์ชัน)
        await execute(
            'ALTER TABLE user_permission ADD UNIQUE KEY idx_user_perm (userId, permissionKey);');
      }
    } catch (e) {
      LoggerService.warning(
          'MySQLService', 'ensureUserPermissionUniqueKey error: $e');
    }
  }

  Future<void> initSystemSettingsTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS system_settings (
        setting_key VARCHAR(100) PRIMARY KEY,
        setting_value MEDIUMTEXT,
        updatedAt DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
      
    ''';
    await execute(sql);
    // ✅ Ensure existing DB column is large enough for base64 images
    await ensureSettingsColumnSize();
  }

  /// เพิ่มขนาด column setting_value จาก TEXT เป็น MEDIUMTEXT สำหรับฐานข้อมูลเดิมที่สร้างด้วย TEXT
  Future<void> ensureSettingsColumnSize() async {
    try {
      const checkSql = '''
        SELECT DATA_TYPE, CHARACTER_MAXIMUM_LENGTH
        FROM information_schema.columns
        WHERE table_schema = DATABASE()
          AND table_name = 'system_settings'
          AND column_name = 'setting_value'
      ''';
      final res = await query(checkSql);
      if (res.isNotEmpty) {
        final dataType =
            (res.first['DATA_TYPE'] ?? '').toString().toLowerCase();
        // ถ้ายังเป็น TEXT (เก็บได้แค่ ~65KB) ให้ ALTER เป็น MEDIUMTEXT (~16MB)
        if (dataType == 'tinytext' || dataType == 'text') {
          LoggerService.info('MySQLService',
              'Upgrading system_settings.setting_value: $dataType → MEDIUMTEXT');
          await execute(
              'ALTER TABLE system_settings MODIFY COLUMN setting_value MEDIUMTEXT');
          LoggerService.info('MySQLService',
              'system_settings.setting_value upgraded to MEDIUMTEXT');
        }
      }
    } catch (e) {
      LoggerService.warning(
          'MySQLService', 'ensureSettingsColumnSize error: $e');
    }
  }

  Future<void> ensureDebtorTransactionColumns() async {
    try {
      final columns = ['balanceBefore', 'balanceAfter'];
      for (var col in columns) {
        final checkSql = '''
          SELECT COUNT(*) as count 
          FROM information_schema.columns 
          WHERE table_schema = DATABASE() 
          AND table_name = 'debtor_transaction' 
          AND column_name = '$col'
        ''';
        final res = await query(checkSql);
        if (res.isNotEmpty &&
            (int.tryParse(res.first['count'].toString()) ?? 0) == 0) {
          LoggerService.info(
              'MySQLService', 'Adding $col column to debtor_transaction...');
          await execute(
              'ALTER TABLE debtor_transaction ADD COLUMN $col DECIMAL(10,2) DEFAULT 0.0;');
        }
      }
    } catch (e) {
      LoggerService.error(
          'MySQLService', 'Error ensuring debtor_transaction columns', e);
    }
  }

  // --- Product Master Data ---
  Future<void> initProductTypeTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS product_type (
        id INT AUTO_INCREMENT PRIMARY KEY,
        name VARCHAR(100) NOT NULL,
        isWeighing TINYINT(1) DEFAULT 0,
        createdAt DATETIME DEFAULT CURRENT_TIMESTAMP,
        updatedAt DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
    ''';
    await execute(sql);

    // Seed default values if empty
    final count = await query('SELECT COUNT(*) as c FROM product_type');
    final c = int.tryParse(count.first['c'].toString()) ?? 0;
    if (c == 0) {
      // Use IGNORE to prevent duplicates if race condition or part-fail
      await execute(
          "INSERT IGNORE INTO product_type (id, name, isWeighing) VALUES (0, 'ทั่วไป', 0)");
      await execute(
          "INSERT IGNORE INTO product_type (id, name, isWeighing) VALUES (1, 'ชั่งน้ำหนัก', 1)");
    }
  }
}
