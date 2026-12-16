import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_preferences/shared_preferences.dart';
import '../../state/auth_provider.dart';

import 'backup_settings_screen.dart';
// Import หน้าจอตั้งค่าย่อยๆ
import 'shop_info_screen.dart';
import 'payment_settings_screen.dart';
import 'general_settings_screen.dart';
import 'printer_settings_screen.dart';
import 'system_settings_screen.dart';
import 'display_settings_screen.dart';
import 'barcode_settings_screen.dart';
import 'expense_management_screen.dart';
import 'connection_settings_screen.dart';
import 'activity_log_screen.dart';
import 'fuel_management_screen.dart';
import '../promotions/reward_management_screen.dart';
import 'fingerprint_settings_screen.dart';
import '../reports/dialogs/tax_persons_manager_dialog.dart';
import '../../widgets/common/pos_hub_menu_grid.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  // --------------------------------------------------------
  // ✅ แก้ไขส่วนนี้: เพิ่มการดึงค่า phone, name80, address80
  // --------------------------------------------------------
  static Future<double> getVatRate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble('vat_rate') ?? 7.0;
  }

  static Future<Map<String, String>> getShopInfo() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      // ข้อมูลทั่วไป (สำหรับ A4/A5 หรือค่าเริ่มต้น)
      'name': prefs.getString('shop_name') ?? 'ร้านส.บริการ ท่าข้าม',
      'address': prefs.getString('shop_address') ?? '123 Phetchabun, Thailand',
      'taxId': prefs.getString('shop_tax_id') ?? '',
      'phone': prefs.getString('shop_phone') ?? '', // ✅ เพิ่มเบอร์โทร
      'footer':
          prefs.getString('shop_footer') ?? 'Thank you for your business.',

      // ข้อมูลเฉพาะ 80mm (สำหรับใบเสร็จอย่างย่อ)
      'name80': prefs.getString('shop_name_80mm') ?? '', // ✅ เพิ่มชื่อย่อ
      'address80':
          prefs.getString('shop_address_80mm') ?? '', // ✅ เพิ่มที่อยู่ย่อ
    };
  }
  // --------------------------------------------------------

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ตั้งค่าระบบ (Settings)',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Builder(
        builder: (context) {
          final auth = ref.watch(authProvider);

          // Define all menu items
          final List<Widget> menuItems = [];

          if (auth.hasSubPermission('access_settings_menu', 'settings_shop_info')) {
            menuItems.add(PosHubMenuCard(
              title: 'ข้อมูลร้านค้า',
              subtitle: '(Shop Profile)',
              icon: Icons.store,
              color: Colors.blue,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ShopInfoScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_payment')) {
            menuItems.add(PosHubMenuCard(
              title: 'การรับเงิน & QR',
              subtitle: '(Payment)',
              icon: Icons.qr_code_2,
              color: Colors.green,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const PaymentSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_printer')) {
            menuItems.add(PosHubMenuCard(
              title: 'เครื่องพิมพ์',
              subtitle: '(Printers)',
              icon: Icons.print,
              color: Colors.indigo,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const PrinterSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_general')) {
            menuItems.add(PosHubMenuCard(
              title: 'ทั่วไป (VAT)',
              subtitle: '(General)',
              icon: Icons.settings_applications,
              color: Colors.orange,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const GeneralSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_display')) {
            menuItems.add(PosHubMenuCard(
              title: 'หน้าจอ & ธีม',
              subtitle: '(Display)',
              icon: Icons.monitor,
              color: Colors.purple,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const DisplaySettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_system')) {
            menuItems.add(PosHubMenuCard(
              title: 'ระบบ & ผู้ใช้',
              subtitle: '(System)',
              icon: Icons.security,
              color: Colors.red,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const SystemSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_scanner')) {
            menuItems.add(PosHubMenuCard(
              title: 'เครื่องอ่านบาร์โค้ด',
              subtitle: '(Scanner)',
              icon: Icons.qr_code_scanner,
              color: Colors.blueGrey,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const BarcodeSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_expenses')) {
            menuItems.add(PosHubMenuCard(
              title: 'จัดการค่าใช้จ่าย',
              subtitle: '(Expenses)',
              icon: Icons.money_off,
              color: Colors.redAccent,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ExpenseManagementScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_connection')) {
            menuItems.add(PosHubMenuCard(
              title: 'การเชื่อมต่อ',
              subtitle: '(Connection)',
              icon: Icons.cloud_sync,
              color: Colors.teal,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ConnectionSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'settings_backup')) {
            menuItems.add(PosHubMenuCard(
              title: 'จัดการข้อมูล',
              subtitle: '(Backup & DB)',
              icon: Icons.storage,
              color: Colors.brown,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const BackupSettingsScreen())),
            ));
          }

          if (auth.hasSubPermission('access_tax_documents', 'tax_manage_persons')) {
            menuItems.add(PosHubMenuCard(
              title: 'รายชื่อบุคคล (ภาษี)',
              subtitle: '(Tax Persons)',
              icon: Icons.badge_outlined,
              color: Colors.indigo,
              onTap: () => TaxPersonsManagerDialog.show(context),
            ));
          }

          if (auth.hasSubPermission('access_settings_menu', 'audit_log')) {
            menuItems.add(PosHubMenuCard(
              title: 'Log ระบบ',
              subtitle: '(System Log)',
              icon: Icons.history,
              color: Colors.blueGrey,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ActivityLogScreen())),
            ));
          }

          // ⛽ Fuel Management
          if (auth.hasSubPermission('access_settings_menu', 'settings_fuel')) {
            menuItems.add(PosHubMenuCard(
              title: 'จัดการน้ำมัน',
              subtitle: '(Fuel & Vehicles)',
              icon: Icons.local_gas_station,
              color: Colors.amber.shade700,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const FuelManagementScreen())),
            ));
          }

          // 🎁 Reward Management
          if (auth.hasSubPermission('access_settings_menu', 'settings_rewards')) {
            menuItems.add(PosHubMenuCard(
              title: 'จัดการของรางวัล',
              subtitle: '(Rewards)',
              icon: Icons.card_giftcard,
              color: Colors.pink,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const RewardManagementScreen())),
            ));
          }

          // 👆 Fingerprint Scanner Settings
          if (auth.hasSubPermission('access_settings_menu', 'settings_fingerprint')) {
            menuItems.add(PosHubMenuCard(
              title: 'สแกนลายนิ้วมือ',
              subtitle: '(Fingerprint)',
              icon: Icons.fingerprint,
              color: Colors.deepPurple,
              onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const FingerprintSettingsScreen())),
            ));
          }

          if (menuItems.isEmpty) {
            return const Center(
              child: Text(
                'ยังไม่ได้รับสิทธิ์เข้าถึงการ์ดใดในหมวดตั้งค่าระบบ',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            );
          }

          return PosHubMenuGrid(children: menuItems);
        },
      ),
    );
  }
}
