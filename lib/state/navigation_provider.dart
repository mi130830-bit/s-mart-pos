import 'package:flutter_riverpod/flutter_riverpod.dart';

final mainNavigationProvider = StateProvider<int>((ref) => 0);

/// Provider ควบคุม Sub-view ของหน้าจอสินค้า/คลัง (ProductManagementScreen)
/// ค่าที่เป็นไปได้: 'MENU', 'LIST', 'ADJUST', 'ADD', 'RETURN', 'CARD', 'DEAD_STOCK', 'IMPORT', 'BARCODE', 'ALERT'
final productManagementViewProvider = StateProvider<String>((ref) => 'MENU');

/// Flag สั่งเปิด Cloud Import Dialog อัตโนมัติเมื่อกระโดดเข้าหน้า ADJUST
final triggerCloudStockImportProvider = StateProvider<bool>((ref) => false);
