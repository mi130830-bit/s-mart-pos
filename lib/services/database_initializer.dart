import 'package:flutter/foundation.dart';
import 'mysql_service.dart';
import 'sales/returns_audit_snapshot.dart';
import 'company_beginning_inventory_data.dart';
import '../repositories/customer_repository.dart';
import '../repositories/product_component_repository.dart';
import '../repositories/expense_repository.dart';
import '../repositories/billing_repository.dart';
import '../repositories/promotion_repository.dart';
import '../repositories/user_repository.dart';
import '../repositories/product_repository.dart';
import '../repositories/sales_repository.dart';
import '../repositories/delivery_history_repository.dart';
import '../repositories/fuel_price_repository.dart';
import '../repositories/vehicle_settings_repository.dart';
import '../repositories/reward_repository.dart';

// HR Repositories
import '../repositories/hr/employee_repository.dart';
import '../repositories/hr/attendance_repository.dart';
import '../repositories/hr/leave_repository.dart';
import '../repositories/hr/advance_repository.dart';
import '../repositories/hr/payroll_repository.dart';

class DatabaseInitializer {
  static final MySQLService _db = MySQLService();

  static Future<void> initialize() async {
    debugPrint('🚀 [DatabaseInitializer]: Starting initialization sequence...');

    try {
      // 1. Ensure Connection
      // ✅ Check config first to avoid exception
      if (!await _db.hasConfig()) {
        debugPrint('⚠️ [DatabaseInitializer]: No config found. Skipping init.');
        return;
      }

      if (!_db.isConnected()) {
        await _db.connect();
      }

      if (!_db.isConnected()) {
        debugPrint(
            '❌ [DatabaseInitializer]: Failed to connect to database. Skipping table init.');
        return;
      }

      // 2. Core Tables (Internal MySQLService)
      debugPrint(
          '📦 [DatabaseInitializer]: Initializing core service tables...');
      await _db.initHeldBillsTable();
      await _db.initOrderPaymentTable();
      await _safeInit('Returns audit snapshots', () => ReturnsAuditSnapshot.ensureSchema(_db));
      await _db.initDebtPaymentReceiptTable();
      await _db.initProductBarcodeTable();
      await _db.initPurchaseOrderTables(); // ✅ PO
      await _db.initUserPermissionTable(); // ✅ Granular Permissions
      await _db
          .initActivityLogTable(); // ✅ Added: Fixes the crash when logging activity
      await _db.initSystemSettingsTable(); // ✅ Global Settings Sync
      await _db.initPosCommandsTable(); // ✅ POS Commands (Local Polling)
      await _db
          .initShopWorkLogTables(); // ✅ Shop Work Logs (Offline-First Migration)

      await _safeInit('Shop work-log stock review columns', () async {
        await _ensureColumn(
            'shop_work_logs', 'stock_checked_at', 'DATETIME NULL');
        await _ensureColumn('shop_work_logs', 'stock_checked_by', 'INT NULL');
        await _ensureColumn('shop_work_logs', 'stock_check_note', 'TEXT NULL');
        await _ensureColumn('shop_work_logs', 'log_type',
            "VARCHAR(32) NOT NULL DEFAULT 'stock_check'");
      });

      await _safeInit('Delivery jobs SQL columns', () async {
        await _ensureColumn('delivery_jobs', 'isDepartureApproved', 'TINYINT(1) NOT NULL DEFAULT 0');
        await _ensureColumn('delivery_jobs', 'driverIdsJson', 'TEXT NULL');
        await _ensureColumn('delivery_jobs', 'vehicleIdsJson', 'TEXT NULL');
        await _ensureColumn('delivery_jobs', 'deliveryTeamJson', 'LONGTEXT NULL');
        await _ensureColumn('delivery_jobs', 'billImageUrlsJson', 'LONGTEXT NULL');
        await _ensureColumn('delivery_jobs', 'proofImage', 'VARCHAR(500) NULL');
        await _ensureColumn('delivery_jobs', 'note', 'TEXT NULL');
        await _ensureColumn('delivery_jobs', 'palletOutQty', 'INT NOT NULL DEFAULT 0');
        await _ensureColumn('delivery_jobs', 'palletType', 'VARCHAR(100) NULL');
        await _ensureColumn('delivery_jobs', 'createdBy', 'VARCHAR(191) NULL');
        await _ensureColumn('delivery_jobs', 'customerNameOverride', 'VARCHAR(255) NULL');
        await _ensureColumn('delivery_jobs', 'customerPhoneOverride', 'VARCHAR(50) NULL');
        await _ensureColumn('delivery_jobs', 'customerAddressOverride', 'TEXT NULL');
        await _ensureColumn('delivery_jobs', 'customerGpsOverride', 'VARCHAR(100) NULL');
        await _ensureColumn('delivery_jobs', 'totalAmountOverride', 'DECIMAL(15,2) NULL');
        await _ensureColumn('delivery_jobs', 'paymentMethodOverride', 'VARCHAR(50) NULL');
        await _ensureColumn('delivery_jobs', 'itemsJson', 'LONGTEXT NULL');
        await _ensureColumn('delivery_jobs', 'updatedAt', 'DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP');
        await _ensureColumn('delivery_jobs', 'completedAt', 'DATETIME NULL');
        try {
          await _db.execute('ALTER TABLE delivery_jobs DROP FOREIGN KEY DeliveryJob_orderId_fkey');
        } catch (_) {}
      });

      // ------------------------------------------------------------------
      // ✅ [AUTO-FIX] ตรวจสอบและเพิ่มคอลัมน์ที่ขาดในตาราง Order
      // ------------------------------------------------------------------
      debugPrint('🔧 [DatabaseInitializer]: Checking & Fixing Order Schema...');
      await _safeInit('Fix Order Columns', () async {
        await _ensureColumn(
            '`order`', 'changeAmount', 'DECIMAL(15,2) DEFAULT 0.00');
        await _ensureColumn(
            '`order`', 'deliveryType', "VARCHAR(50) DEFAULT 'none'");
        await _ensureColumn('`order`', 'userId', 'INT NULL');
        await _db.ensureOrderIdempotencySchema();
        // เพิ่ม conversionFactor ใน orderitem (สำหรับหน่วยนับ)
        await _ensureColumn(
            'orderitem', 'conversionFactor', 'DECIMAL(15,4) DEFAULT 1.000');
      });

      // ✅ [Phase 3 Safe Returns] ตรวจสอบและเพิ่มคอลัมน์เชื่อมโยงการคืนสินค้าใน orderitem และ order
      await _safeInit('Return Linkage Schema in orderitem and order', () async {
        await _ensureColumn(
            'orderitem', 'original_order_item_id', 'INT NULL');
        await _ensureColumn(
            'orderitem', 'original_order_id', 'INT NULL');
        await _ensureColumn(
            'orderitem', 'original_order_number', 'VARCHAR(50) NULL');
        await _ensureColumn(
            'orderitem', 'return_reason', 'TEXT NULL');
        await _ensureColumn(
            'orderitem', 'return_approved_by', 'INT NULL');
        await _ensureColumn(
            'orderitem', 'allocated_bill_discount', 'DECIMAL(15,4) DEFAULT 0.0000');
        await _ensureColumn(
            '`order`', 'return_reference_order_id', 'INT NULL');
        await _ensureIndex(
            'orderitem', 'idx_orderitem_orig_item', 'original_order_item_id');
        await _ensureIndex(
            'orderitem', 'idx_orderitem_orig_order', 'original_order_id');
      });

      // ✅ [AUTO-FIX] เพิ่มคอลัมน์ Sale ในตาราง Supplier
      await _safeInit('Fix Supplier Columns', () async {
        await _ensureColumn('supplier', 'saleName', 'VARCHAR(200) NULL');
        await _ensureColumn('supplier', 'saleLineId', 'VARCHAR(200) NULL');
      });

      // ✅ [AUTO-FIX] เพิ่มคอลัมน์ isActive ในตาราง Product
      await _safeInit('Fix Product Columns', () async {
        await _ensureColumn('product', 'isActive', 'TINYINT(1) DEFAULT 1');
        await _ensureColumn('product', 'deleteReason', 'TEXT NULL');
        await _ensureColumn('product', 'deletedAt', 'DATETIME NULL');
        await _ensureColumn(
            'product', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
        await _ensureColumn(
            'product', 'company_stock_qty', 'DECIMAL(15,4) NOT NULL DEFAULT 0.0000');
        await _ensureColumn(
            'product', 'company_lot_source', 'VARCHAR(50) NULL');
        await _ensureIndex('product', 'idx_product_owner_type', 'owner_type');
      });

      // ✅ [TAX DUAL-ENTITY 2027] เพิ่มคอลัมน์แยกนิติบุคคล (COMPANY vs PERSONAL_OLD) ใน order, purchase_order, stockledger
      await _safeInit('Dual Entity Tax Schema (COMPANY vs PERSONAL_OLD)', () async {
        await _ensureColumn(
            '`order`', 'bill_entity', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
        await _ensureColumn(
            '`order`', 'cash_bill_no', 'VARCHAR(50) NULL');
        await _ensureIndex('`order`', 'idx_order_bill_entity', 'bill_entity');
        await _ensureColumn(
            'purchase_order', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
        await _ensureColumn(
            'stockledger', 'owner_type', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'");
        await _seedCompanyBeginningInventoryFlags();
      });

      // ✅ [AUTO-FIX] เพิ่มคอลัมน์ Soft Delete และ Credit Limit ในตาราง Customer
      await _safeInit('Fix Customer Columns', () async {
        await _ensureColumn('customer', 'isDeleted', 'TINYINT(1) DEFAULT 0');
        await _ensureColumn('customer', 'deleteReason', 'TEXT NULL');
        await _ensureColumn('customer', 'deletedAt', 'DATETIME NULL');
        // ✅ เพิ่ม creditLimit (จำเป็นสำหรับจัดการวงเงินลูกหนี้)
        await _ensureColumn('customer', 'creditLimit', 'DOUBLE DEFAULT NULL');
      });

      // ✅ [AUTO-FIX] เพิ่มคอลัมน์ Void Status ในตาราง Order
      await _safeInit('Fix Order Columns Extra', () async {
        await _ensureColumn('`order`', 'voidReason', 'TEXT NULL');
      });

      // ✅ [AUTO-FIX] เพิ่มคอลัมน์ Soft Delete และ Receipt Link ในตาราง Debtor Transaction
      await _safeInit('Fix Debtor Transaction Columns', () async {
        await _ensureColumn(
            'debtor_transaction', 'isDeleted', 'TINYINT(1) DEFAULT 0');
        await _ensureColumn('debtor_transaction', 'deleteReason', 'TEXT NULL');
        await _ensureColumn('debtor_transaction', 'deletedAt', 'DATETIME NULL');
        await _ensureColumn('debtor_transaction', 'receiptId', 'INT NULL');
        await _ensureColumn(
            'debtor_transaction', 'paymentMethod', 'VARCHAR(20) NULL');
      });

      // ------------------------------------------------------------------
      // 3. Repository Tables
      // We call them sequentially to avoid "Metadata Lock" issues if they touch same structures
      debugPrint('📦 [DatabaseInitializer]: Initializing repository tables...');

      // Schema Update
      await _safeInit('Branch Columns Update', () => _db.ensureBranchColumns());
      await _safeInit(
          'PO Columns Update', () => _db.ensurePurchaseOrderColumns());

      // ✅ [Partial Receive & Retail Price] Add receivedQuantity and retailPrice
      await _safeInit('PO Items Schema', () async {
        await _ensureColumn('purchase_order_item', 'receivedQuantity',
            'DECIMAL(15,2) DEFAULT 0.00');
        await _ensureColumn('purchase_order_item', 'retailPrice',
            'DECIMAL(15,4) NOT NULL DEFAULT 0.00');
        await _db.execute(
            'ALTER TABLE purchase_order_item MODIFY COLUMN quantity DECIMAL(15,4) NOT NULL');
        await _db.execute(
            'ALTER TABLE purchase_order_item MODIFY COLUMN costPrice DECIMAL(15,4) NOT NULL');
        await _db.execute(
            'ALTER TABLE purchase_order_item MODIFY COLUMN total DECIMAL(15,2) NOT NULL');
      });

      // ✅ [Partial Receive] Update Status ENUM
      await _safeInit('PO Status ENUM Update', () async {
        await _db.execute(
            "ALTER TABLE purchase_order MODIFY COLUMN status ENUM('DRAFT', 'ORDERED', 'RECEIVED', 'CANCELLED', 'PARTIAL') DEFAULT 'DRAFT'");
      });

      // Customer & Tiers
      await _safeInit('Customer Ledger & Tiers',
          () => CustomerRepository().initLedgerTable());

      // Products & Components
      await _safeInit('Products', () => ProductRepository().initTable());
      await _safeInit('Product Components',
          () => ProductComponentRepository().createTableIfNeeded());

      // Sales & Billing
      await _safeInit('Sales (Schema)', () => SalesRepository().initTable());
      await _safeInit('Billing Notes', () => BillingRepository().initTable());
      await _safeInit(
          'Delivery History', () => DeliveryHistoryRepository().initTable());
      await _safeInit('Delivery History Schema', () async {
        // Ensure new columns exist for existing installs
        await _ensureColumn(
            'delivery_history', 'customerPhone', 'VARCHAR(50) NULL');
        await _ensureColumn('delivery_history', 'locationUrl', 'TEXT NULL');
        await _ensureColumn('delivery_history', 'receiptUrl', 'TEXT NULL');
        await _ensureIndex(
            'delivery_history', 'idx_delivery_history_vehicle', 'vehiclePlate');
        await _ensureIndex('delivery_history', 'idx_delivery_history_firebase',
            'firebaseJobId');
      });

      // ⛽ Fuel Management Tables
      await _safeInit('Fuel Prices', () => FuelPriceRepository().initTable());
      await _safeInit(
          'Vehicle Settings', () => VehicleSettingsRepository().initTable());

      // Others
      await _safeInit('Expenses', () => ExpenseRepository().initTable());
      await _safeInit('Promotions', () => PromotionRepository().initTable());
      await _safeInit('Rewards', () => RewardRepository().initTable());

      // 🧑‍💼 HR & Payroll Tables
      await _safeInit(
          'Employee Profiles', () => EmployeeRepository().initTable());
      await _safeInit(
          'Attendance Logs', () => AttendanceRepository().initTable());
      await _safeInit('Leave Requests', () => LeaveRepository().initTable());
      await _safeInit(
          'Advance Payments', () => AdvanceRepository().initTable());
      await _safeInit('Payroll Records', () => PayrollRepository().initTable());

      await _safeInit('Shift Summary', () async {
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS shift_summary (
            id INT PRIMARY KEY AUTO_INCREMENT,
            openedAt DATETIME NOT NULL,
            closedAt DATETIME NOT NULL,
            closedBy VARCHAR(100) NULL,
            openingCash DECIMAL(15,2) DEFAULT 0.00,
            expectedCash DECIMAL(15,2) DEFAULT 0.00,
            actualCash DECIMAL(15,2) DEFAULT 0.00,
            difference DECIMAL(15,2) DEFAULT 0.00,
            totalSales DECIMAL(15,2) DEFAULT 0.00,
            totalCash DECIMAL(15,2) DEFAULT 0.00,
            totalTransfer DECIMAL(15,2) DEFAULT 0.00,
            totalCredit DECIMAL(15,2) DEFAULT 0.00,
            expenseAmount DECIMAL(15,2) DEFAULT 0.00,
            note TEXT NULL,
            createdAt TIMESTAMP DEFAULT CURRENT_TIMESTAMP
          )
        ''');
      });

      // ✅ Upgrade shift_summary.closedBy from INT to VARCHAR(100) in case it was already created
      await _safeInit('Shift Summary (Schema Upgrade)', () async {
        try {
          await _db.execute(
              'ALTER TABLE shift_summary MODIFY COLUMN closedBy VARCHAR(100) NULL');
        } catch (e) {
          debugPrint(
              'Notice: shift_summary.closedBy modify skipped or not needed: \$e');
        }
      });

      // 📦 Stock Claims & Write-Off Ledger Types
      await _safeInit('Stock Claims Table', () async {
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS stock_claims (
            id INT AUTO_INCREMENT PRIMARY KEY,
            claim_no VARCHAR(50) NOT NULL UNIQUE,
            branch_id INT NOT NULL DEFAULT 1,
            product_id INT NOT NULL,
            product_name VARCHAR(255) NOT NULL,
            quantity DECIMAL(15, 4) NOT NULL DEFAULT 1.0000,
            unit VARCHAR(50) NULL,
            supplier_id INT NULL,
            supplier_name VARCHAR(200) NULL,
            serial_number VARCHAR(100) NULL,
            reason VARCHAR(255) NOT NULL,
            status ENUM('PENDING', 'SENT_SUPPLIER', 'RESOLVED_REPLACED', 'RESOLVED_REFUNDED', 'REJECTED', 'CANCELLED') NOT NULL DEFAULT 'PENDING',
            image_url VARCHAR(500) NULL,
            created_by INT NULL,
            created_by_name VARCHAR(100) NULL,
            resolved_by INT NULL,
            resolved_by_name VARCHAR(100) NULL,
            resolved_at DATETIME NULL,
            resolved_note TEXT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            INDEX idx_stock_claims_status (status),
            INDEX idx_stock_claims_product (product_id),
            INDEX idx_stock_claims_sn (serial_number),
            INDEX idx_stock_claims_created (created_at)
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
        ''');
        try {
          await _db.execute('ALTER TABLE stockledger MODIFY COLUMN transactionType VARCHAR(50) NOT NULL');
        } catch (_) {}
      });

      // 🪵 Customer Pallet Ledger & Container Tracking
      await _safeInit('Customer Pallet Ledger Table', () async {
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS customer_pallet_ledger (
            id INT AUTO_INCREMENT PRIMARY KEY,
            branch_id INT NOT NULL DEFAULT 1,
            customer_id INT NOT NULL,
            pallet_type VARCHAR(50) NOT NULL DEFAULT 'WOODEN_PALLET',
            order_id INT NULL,
            job_id VARCHAR(100) NULL,
            driver_id INT NULL,
            driver_name VARCHAR(100) NULL,
            qty_out INT NOT NULL DEFAULT 0,
            qty_in INT NOT NULL DEFAULT 0,
            deposit_per_unit DECIMAL(10,2) NOT NULL DEFAULT 0.00,
            note VARCHAR(255) NULL,
            idempotency_key VARCHAR(100) NULL UNIQUE,
            created_by INT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_pallet_cust_type (customer_id, pallet_type),
            INDEX idx_pallet_order (order_id),
            INDEX idx_pallet_job (job_id),
            INDEX idx_pallet_created (created_at)
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
        ''');
      });

      // ✨ Product Relations & Smart Upsell Table
      await _safeInit('Product Relations Table', () async {
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS product_relations (
            id INT AUTO_INCREMENT PRIMARY KEY,
            primary_product_id INT NULL,
            primary_category_id INT NULL,
            related_product_id INT NOT NULL,
            relation_type ENUM('ACCESSORY', 'UP_SELL', 'CROSS_SELL') NOT NULL DEFAULT 'ACCESSORY',
            priority INT NOT NULL DEFAULT 0,
            is_active TINYINT(1) NOT NULL DEFAULT 1,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY uq_prod_rel (primary_product_id, related_product_id),
            UNIQUE KEY uq_cat_rel (primary_category_id, related_product_id),
            INDEX idx_rel_primary_prod (primary_product_id, is_active),
            INDEX idx_rel_primary_cat (primary_category_id, is_active),
            INDEX idx_rel_related_prod (related_product_id)
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
        ''');
      });

      await _safeInit('Promotions (Schema Upgrade)', () async {
        await _ensureColumn(
            'promotion', 'type', "VARCHAR(50) DEFAULT 'simple'");
        await _ensureColumn('promotion', 'start_time', 'VARCHAR(10) NULL');
        await _ensureColumn('promotion', 'end_time', 'VARCHAR(10) NULL');
        await _ensureColumn('promotion', 'days_of_week', 'VARCHAR(20) NULL');
        await _ensureColumn('promotion', 'member_only', 'TINYINT(1) DEFAULT 0');
        await _ensureColumn('promotion', 'priority', 'INT DEFAULT 0');
        await _ensureColumn('promotion', 'conditions', 'JSON NULL');
        await _ensureColumn('promotion', 'rewards', 'JSON NULL');
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS order_promotion_usage (
            id INT AUTO_INCREMENT PRIMARY KEY,
            order_id INT NOT NULL,
            promotion_id INT NOT NULL,
            promotion_name VARCHAR(255) NOT NULL,
            promotion_type VARCHAR(50) NOT NULL DEFAULT 'simple',
            discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            promo_snapshot JSON NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_opu_promo_order (order_id),
            INDEX idx_opu_promo_id (promotion_id)
          ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
        ''');
      });

      // 5. Performance Indices
      debugPrint('⚡ [DatabaseInitializer]: Optimizing indices...');
      await _safeInit('Product Indices', () async {
        await _ensureIndex('product', 'idx_product_barcode', 'barcode');
        await _ensureIndex('product', 'idx_product_name', 'name');
      });
      await _safeInit('Customer Indices', () async {
        await _ensureIndex('customer', 'idx_customer_phone', 'phone');
        await _ensureIndex('customer', 'idx_customer_name', 'firstName');
      });

      // ✅ [Line CRM] Add Line User ID Columns
      await _safeInit('Line CRM Columns', () async {
        await _ensureColumn('customer', 'line_user_id', 'VARCHAR(255) NULL');
        await _ensureIndex('customer', 'idx_customer_line_id', 'line_user_id');

        await _ensureColumn(
            'customer', 'line_display_name', 'VARCHAR(255) NULL');
        await _ensureColumn('customer', 'line_picture_url', 'TEXT NULL');
      });

      // 4. Data Seeding & Schema Checks
      debugPrint(
          '📦 [DatabaseInitializer]: Running data seeding and schema checks...');
      await _safeInit(
          'Default Admin', () => UserRepository().initializeDefaultAdmin());

      // 6. ✅ Quick Menu & Barcode Templates (Synced)
      debugPrint('📦 [DatabaseInitializer]: Initializing synced UI tables...');
      await _safeInit('Quick Menu Tables', () async {
        // Page Names
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS quick_menu_page (
            id INT PRIMARY KEY,
            name VARCHAR(100) NOT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
          )
        ''');

        // Items
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS quick_menu_item (
            page_id INT NOT NULL,
            slot_id INT NOT NULL,
            product_id INT NOT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (page_id, slot_id)
          )
        ''');
      });

      await _safeInit('Barcode Template Table', () async {
        await _db.execute('''
          CREATE TABLE IF NOT EXISTS barcode_template (
            id VARCHAR(50) PRIMARY KEY,
            name VARCHAR(100) NOT NULL,
            content_json JSON NOT NULL,
            updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
          )
        ''');
      });
      debugPrint('🧹 [DatabaseInitializer]: Running auto-cleanup...');
      await _safeInit('Cleanup Recycle Bin', () async {
        await ProductRepository().cleanOldDeletedProducts();
        await CustomerRepository().cleanOldDeletedCustomers();
      });

      debugPrint('✅ [DatabaseInitializer]: Initialization complete.');
    } catch (e) {
      debugPrint(
          '❌ [DatabaseInitializer]: Fatal error during initialization: $e');
    }
  }

  /// ซิงค์สถานะสินค้า กอง A (COMPANY 1,734 รายการ) และ กอง B (PERSONAL_OLD + สินค้าเสมือน)
  /// ให้ตรงตามสัญญาโอนย้ายสต๊อก 4.5 ล้านบาทโดยอัตโนมัติ
  static Future<void> _seedCompanyBeginningInventoryFlags() async {
    final markerRows = await _db.query(
        "SELECT setting_value FROM system_settings WHERE setting_key = 'company_transition_mode_v2'");
    final currentMode = markerRows.isNotEmpty
        ? markerRows.first['setting_value']?.toString()
        : null;

    // บังคับสินค้าเสมือนให้อยู่กอง B (PERSONAL_OLD) เสมอ 100%
    await _db.execute('''
      UPDATE product
      SET owner_type = 'PERSONAL_OLD', company_stock_qty = 0, company_lot_source = NULL
      WHERE TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95')
    ''');

    if (currentMode != null && currentMode.isNotEmpty) return;

    // ค่าเริ่มต้นช่วง พ.ย. - ธ.ค. 2569: แยกเฉพาะของที่โอน/รับเข้าบริษัทจริง (VAT งวด 1 + PO บริษัท พ.ย. 69)
    // เพื่อไม่ให้บล็อกการขายหน้าร้านของสินค้ากรรมการ 1,597 รายการก่อนถึงวัน Cutover 1 ม.ค. 70
    // await applyTransitionStockSeparation(includeVatLot2Dec69: false);
  }

  /// โหมดช่วงเปลี่ยนผ่าน (พ.ย. – ธ.ค. 2569):
  /// แยกเฉพาะสต๊อกที่โอนเข้าบริษัทแล้ว (VAT งวดที่ 1 พ.ย. 69 = 4 รายการ, และเลือกเพิ่มงวดที่ 2 ธ.ค. 69 = 53 รายการได้)
  /// รวมกับสินค้าที่รับเข้าใหม่ผ่านใบรับสินค้า PO ของบริษัทตั้งแต่ 1 พ.ย. 2569 เป็นต้นไป
  static Future<void> applyTransitionStockSeparation({
    bool includeVatLot2Dec69 = false,
  }) async {
    debugPrint(
        '🔄 [Tax2027]: Applying Transition Stock Separation (includeVatLot2Dec69: $includeVatLot2Dec69)...');

    // 1. รีเซ็ตทุกรายการให้เป็นฝั่งบุคคลธรรมดาก่อน
    await _db.execute('''
      UPDATE product
      SET owner_type = 'PERSONAL_OLD',
          company_stock_qty = 0,
          company_lot_source = NULL
    ''');

    // 2. ล็อกรายการบิล VAT งวดที่ 1 (พ.ย. 69 - 4 รายการ) และงวดที่ 2 (ธ.ค. 69 - 53 รายการ ถ้าเลือก)
    final targetLots = <String>{
      'VAT_LOT1_NOV69',
      if (includeVatLot2Dec69) 'VAT_LOT2_DEC69',
    };
    for (final entry in CompanyBeginningInventoryData.items.entries) {
      if (targetLots.contains(entry.value.lot)) {
        await _db.execute('''
          UPDATE product
          SET owner_type = 'COMPANY',
              company_stock_qty = :qty,
              company_lot_source = :lot
          WHERE id = :id
        ''', {
          'qty': entry.value.qty,
          'lot': entry.value.lot,
          'id': entry.key,
        });
      }
    }

    // 3. บวกยอดสินค้าที่รับเข้าใหม่ผ่าน PO ของบริษัทตั้งแต่ 1 พ.ย. 2569
    final novPoItems = await _db.query('''
      SELECT poi.productId, SUM(poi.quantity) AS sum_qty
      FROM purchase_order_item poi
      JOIN purchase_order po ON poi.poId = po.id
      WHERE po.createdAt >= '2026-11-01'
        AND po.status = 'RECEIVED'
        AND COALESCE(po.owner_type, 'COMPANY') = 'COMPANY'
        AND poi.productId IS NOT NULL
      GROUP BY poi.productId
    ''');

    for (final r in novPoItems) {
      final pid = int.tryParse(r['productId']?.toString() ?? '');
      final qty = double.tryParse(r['sum_qty']?.toString() ?? '0') ?? 0.0;
      if (pid != null && qty > 0) {
        await _db.execute('''
          UPDATE product
          SET owner_type = 'COMPANY',
              company_stock_qty = COALESCE(company_stock_qty, 0) + :qty,
              company_lot_source = COALESCE(company_lot_source, 'PO_COMPANY')
          WHERE id = :id
        ''', {'qty': qty, 'id': pid});
      }
    }

    // 4. บังคับสินค้าเสมือนให้อยู่กอง B เสมอ
    await _db.execute('''
      UPDATE product
      SET owner_type = 'PERSONAL_OLD', company_stock_qty = 0, company_lot_source = NULL
      WHERE TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95')
    ''');

    final modeVal = includeVatLot2Dec69 ? 'TRANSITION_DEC69' : 'TRANSITION_NOV69';
    await _db.execute('''
      INSERT INTO system_settings (setting_key, setting_value)
      VALUES ('company_transition_mode_v2', :val)
      ON DUPLICATE KEY UPDATE setting_value = :val
    ''', {'val': modeVal});
  }

  /// โหมดวัน Cutover (1 ม.ค. 2570):
  /// โอนบิล VAT ทั้ง 137 รายการ (500,000 บาท) เข้ากอง A บริษัทเต็มรูปแบบ (งวด 1-3) + บวกยอด PO บริษัทที่รับเข้าตั้งแต่ พ.ย. 69
  static Future<void> forceReseedCompanyInventoryFlags() async {
    debugPrint('🏢 [Tax2027]: Seeding full 137 VAT transfer products (~500,000 THB) for 1 Jan 2570 Cutover...');
    await _db.execute('''
      UPDATE product
      SET owner_type = 'PERSONAL_OLD',
          company_stock_qty = 0,
          company_lot_source = NULL
    ''');

    final byLot = <String, List<int>>{};
    CompanyBeginningInventoryData.items.forEach((pid, info) {
      byLot.putIfAbsent(info.lot, () => []).add(pid);
    });

    for (final entry in byLot.entries) {
      final idsCsv = entry.value.join(',');
      await _db.execute('''
        UPDATE product
        SET owner_type = 'COMPANY',
            company_lot_source = :lot
        WHERE id IN ($idsCsv)
      ''', {'lot': entry.key});
    }

    final entries = CompanyBeginningInventoryData.items.entries.toList();
    const batchSize = 250;
    for (var i = 0; i < entries.length; i += batchSize) {
      final chunk = entries.sublist(
          i, i + batchSize > entries.length ? entries.length : i + batchSize);
      final cases = chunk
          .map((e) => 'WHEN ${e.key} THEN ${e.value.qty}')
          .join(' ');
      final ids = chunk.map((e) => e.key).join(',');
      await _db.execute('''
        UPDATE product
        SET company_stock_qty = CASE id $cases ELSE company_stock_qty END
        WHERE id IN ($ids)
      ''');
    }

    // บวกยอดสินค้าที่รับเข้าใหม่ผ่าน PO ของบริษัทตั้งแต่ 1 พ.ย. 2569 ด้วย
    final novPoItems = await _db.query('''
      SELECT poi.productId, SUM(poi.quantity) AS sum_qty
      FROM purchase_order_item poi
      JOIN purchase_order po ON poi.poId = po.id
      WHERE po.createdAt >= '2026-11-01'
        AND po.status = 'RECEIVED'
        AND COALESCE(po.owner_type, 'COMPANY') = 'COMPANY'
        AND poi.productId IS NOT NULL
      GROUP BY poi.productId
    ''');
    for (final r in novPoItems) {
      final pid = int.tryParse(r['productId']?.toString() ?? '');
      final qty = double.tryParse(r['sum_qty']?.toString() ?? '0') ?? 0.0;
      if (pid != null && qty > 0) {
        await _db.execute('''
          UPDATE product
          SET owner_type = 'COMPANY',
              company_stock_qty = COALESCE(company_stock_qty, 0) + :qty,
              company_lot_source = COALESCE(company_lot_source, 'PO_COMPANY')
          WHERE id = :id
        ''', {'qty': qty, 'id': pid});
      }
    }

    await _db.execute('''
      UPDATE product
      SET owner_type = 'PERSONAL_OLD', company_stock_qty = 0, company_lot_source = NULL
      WHERE TRIM(name) IN ('ดิน', 'ดินถุง', 'ดีเซล', 'แก๊สโซฮอล์ 95', 'แก๊สฯ 95')
    ''');

    await _db.execute('''
      INSERT INTO system_settings (setting_key, setting_value)
      VALUES ('company_transition_mode_v2', 'CUTOVER_JAN70_1734')
      ON DUPLICATE KEY UPDATE setting_value = 'CUTOVER_JAN70_1734'
    ''');
  }

  static Future<void> _safeInit(
      String name, Future<void> Function() action) async {
    try {
      await action();
      debugPrint('   - $name: OK');
    } catch (e) {
      debugPrint('   - $name: FAILED ($e)');
    }
  }

  static Future<void> _ensureIndex(
      String table, String indexName, String column) async {
    try {
      final res = await _db
          .query("SHOW INDEX FROM $table WHERE Key_name = '$indexName'");
      if (res.isEmpty) {
        await _db.execute('CREATE INDEX $indexName ON $table ($column)');
        debugPrint('     + Created index: $indexName');
      }
    } catch (e) {
      // Ignored
    }
  }

  static Future<void> _ensureColumn(
      String table, String columnName, String columnType) async {
    try {
      // Remove backticks for checking column name in information_schema or SHOW COLUMNS
      // But table might have backticks.
      // Easiest is SHOW COLUMNS
      // 'SHOW COLUMNS FROM `order` LIKE 'changeAmount''
      final res =
          await _db.query("SHOW COLUMNS FROM $table LIKE '$columnName'");
      if (res.isEmpty) {
        await _db
            .execute('ALTER TABLE $table ADD COLUMN $columnName $columnType');
        debugPrint("   ✅ Added column: $columnName to $table");
      }
    } catch (e) {
      // If still fails, log but don't crash
      // debugPrint('   ⚠️ Failed to ensure column $columnName: $e');
    }
  }
}
