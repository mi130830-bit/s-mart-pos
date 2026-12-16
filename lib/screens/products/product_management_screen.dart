import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../state/auth_provider.dart';
import '../../state/navigation_provider.dart';
import '../../widgets/common/pos_hub_menu_grid.dart';
import 'product_list_view.dart';
import 'stock_ops_view.dart';
import 'product_import_screen.dart';
import 'barcode_printing_screen.dart';
import '../stock/stock_alert_screen.dart'; // ✅ Added import
import 'dead_stock_screen.dart'; // ✅ Dead Stock Report Screen
import 'stock_write_off_claims_screen.dart'; // ✅ ตัดสต็อกพิเศษ & ของรอเคลม
import '../promotions/promotion_list_screen.dart'; // ✅ โปรโมชัน & ของแถม

class ProductManagementScreen extends ConsumerStatefulWidget {
  const ProductManagementScreen({super.key});

  @override
  ConsumerState<ProductManagementScreen> createState() =>
      _ProductManagementScreenState();
}

class _ProductManagementScreenState extends ConsumerState<ProductManagementScreen> {
  String get _currentView => ref.watch(productManagementViewProvider);

  // ชื่อ Title Bar เปลี่ยนตามหน้า
  String get _appBarTitle {
    final currentView = _currentView;
    switch (currentView) {
      case 'LIST':
        return 'จัดการสินค้า (Products)';
      case 'ADJUST':
        return 'เช็ค/ปรับปรุงสต็อก (Adjust)';
      case 'ADD':
        return 'รับเข้าสินค้า (Stock In)';
      case 'RETURN':
        return 'รับคืนสินค้า (Return In)';
      case 'CARD':
        return 'รายงาน Stock Card';
      case 'DEAD_STOCK': // ✅ สินค้าไม่เคลื่อนไหว
        return 'รายงานสินค้าไม่เคลื่อนไหว (Dead Stock)';
      case 'IMPORT': // ✅ 2. เพิ่มชื่อหัวข้อ
        return 'นำเข้าสินค้าจากไฟล์ (Import)';
      case 'BARCODE':
        return 'พิมพ์บาร์โค้ด (Print Barcode)';
      case 'ALERT':
        return 'แจ้งของหมด / แจ้งซ่อม';
      case 'WRITE_OFF_CLAIMS':
        return 'ตัดสต็อกพิเศษ / ของรอเคลม (Write-off & Claims)';
      case 'PROMOTIONS':
        return 'โปรโมชัน & ของแถม (Promotions)';
      default:
        return 'เมนูคลังสินค้า';
    }
  }

  void _navigateTo(String view) {
    ref.read(productManagementViewProvider.notifier).state = view;
  }

  // กด Back จะกลับมาหน้า Menu ก่อน
  void _goBack() {
    final currentView = ref.read(productManagementViewProvider);
    if (currentView == 'MENU') {
      Navigator.pop(context);
    } else {
      ref.read(productManagementViewProvider.notifier).state = 'MENU';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_appBarTitle,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        leading: _currentView != 'MENU'
            ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: _goBack)
            : null,
        automaticallyImplyLeading: false,
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: KeyedSubtree(
          key: ValueKey(_currentView),
          child: _buildBody(),
        ),
      ),
    );
  }

  Widget _buildBody() {
    // เลือกหน้าจอที่จะแสดงตาม State
    switch (_currentView) {
      case 'LIST':
        return const ProductListSection();
      case 'ADJUST':
        return const StockOperationTab(operationType: 'ADJUST');
      case 'ADD':
        return const StockOperationTab(operationType: 'ADD');
      case 'RETURN':
        return const StockOperationTab(operationType: 'RETURN');
      case 'CARD':
        return const StockOperationTab(operationType: 'CARD');
      case 'DEAD_STOCK': // ✅ แสดงหน้าจอ Dead Stock
        return const DeadStockScreen();
      case 'IMPORT': // ✅ 3. เรียกหน้าจอ Import
        return const ProductImportScreen();
      case 'BARCODE':
        return const BarcodePrintingScreen();
      case 'ALERT':
        return const StockAlertScreen();
      case 'WRITE_OFF_CLAIMS':
        return const StockWriteOffClaimsScreen();
      case 'PROMOTIONS':
        return const PromotionListScreen(embedded: true);
      default:
        return _buildMenu();
    }
  }

  Widget _buildMenu() {
    final auth = ref.watch(authProvider);

    // List of visible menu items
    final List<Widget> menuItems = [
      if (auth.hasSubPermission('manage_stock', 'manage_product'))
        PosHubMenuCard(
          title: 'รายการสินค้า',
          subtitle: '(Product List)',
          icon: Icons.list_alt,
          color: Colors.blue,
          onTap: () => _navigateTo('LIST'),
        ),
      if (auth.hasSubPermission('manage_stock', 'stock_alert'))
        PosHubMenuCard(
          title: 'แจ้งของหมด',
          subtitle: '(Stock Alert)',
          icon: Icons.notification_important,
          color: Colors.redAccent,
          onTap: () => _navigateTo('ALERT'),
        ),
      if (auth.hasSubPermission('manage_stock', 'receive_stock'))
        PosHubMenuCard(
          title: 'รับเข้าสินค้า',
          subtitle: '(Stock In)',
          icon: Icons.add_box,
          color: Colors.green,
          onTap: () => _navigateTo('ADD'),
        ),
      if (auth.hasSubPermission('manage_stock', 'return_stock'))
        PosHubMenuCard(
          title: 'รับคืนสินค้า',
          subtitle: '(Return In)',
          icon: Icons.assignment_return,
          color: Colors.orange,
          onTap: () => _navigateTo('RETURN'),
        ),
      if (auth.hasSubPermission('manage_stock', 'adjust_stock'))
        PosHubMenuCard(
          title: 'เช็ค/ปรับสต็อก',
          subtitle: '(Adjust)',
          icon: Icons.inventory,
          color: Colors.purple,
          onTap: () => _navigateTo('ADJUST'),
        ),
      if (auth.hasSubPermission('manage_stock', 'stock_write_off_claims'))
        PosHubMenuCard(
          title: 'ตัดใช้เอง/ชำรุด/รอเคลม',
          subtitle: '(Write-Off & Claims)',
          icon: Icons.fact_check_rounded,
          color: Colors.indigo,
          onTap: () => _navigateTo('WRITE_OFF_CLAIMS'),
        ),
      if (auth.hasSubPermission('manage_stock', 'view_stock_card'))
        PosHubMenuCard(
          title: 'ความเคลื่อนไหว',
          subtitle: '(Stock Card)',
          icon: Icons.history,
          color: Colors.brown,
          onTap: () => _navigateTo('CARD'),
        ),
      if (auth.hasSubPermission('manage_stock', 'dead_stock'))
        PosHubMenuCard(
          title: 'สินค้าไม่เคลื่อนไหว',
          subtitle: '(Dead Stock)',
          icon: Icons.pause_circle_filled,
          color: Colors.blueGrey,
          onTap: () => _navigateTo('DEAD_STOCK'),
        ),
      if (auth.hasSubPermission('manage_stock', 'import_product'))
        PosHubMenuCard(
          title: 'นำเข้าสินค้า',
          subtitle: '(Import Excel)',
          icon: Icons.cloud_upload,
          color: Colors.teal,
          onTap: () => _navigateTo('IMPORT'),
        ),
      if (auth.hasSubPermission('manage_stock', 'print_barcode'))
        PosHubMenuCard(
          title: 'พิมพ์บาร์โค้ด',
          subtitle: '(Barcodes)',
          icon: Icons.qr_code_2,
          color: Colors.deepPurple,
          onTap: () => _navigateTo('BARCODE'),
        ),
      if (auth.hasSubPermission('manage_stock', 'manage_promotions'))
        PosHubMenuCard(
          title: 'โปรโมชัน & ของแถม',
          subtitle: '(Promotions)',
          icon: Icons.local_offer,
          color: Colors.pink,
          onTap: () => _navigateTo('PROMOTIONS'),
        ),
    ];

    if (menuItems.isEmpty) {
      return const Center(
        child: Text(
          'ยังไม่ได้รับสิทธิ์เข้าถึงการ์ดใดในหมวดสินค้า/คลัง',
          style: TextStyle(fontSize: 16, color: Colors.grey),
        ),
      );
    }

    return PosHubMenuGrid(children: menuItems);
  }
}
