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
      body: Padding(
          padding: const EdgeInsets.all(20),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final auth = ref.watch(authProvider);

              // Define all menu items
              final List<Widget> menuItems = [];

              if (auth.hasSubPermission('access_settings_menu', 'settings_shop_info')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'ข้อมูลร้านค้า\n(Shop Profile)',
                  icon: Icons.store,
                  color: Colors.blue,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ShopInfoScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_payment')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'การรับเงิน & QR\n(Payment)',
                  icon: Icons.qr_code_2,
                  color: Colors.green,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const PaymentSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_printer')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'เครื่องพิมพ์\n(Printers)',
                  icon: Icons.print,
                  color: Colors.indigo,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const PrinterSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_general')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'ทั่วไป (VAT)\n(General)',
                  icon: Icons.settings_applications,
                  color: Colors.orange,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const GeneralSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_display')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'หน้าจอ & ธีม\n(Display)',
                  icon: Icons.monitor,
                  color: Colors.purple,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const DisplaySettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_system')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'ระบบ & ผู้ใช้\n(System)',
                  icon: Icons.security,
                  color: Colors.red,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const SystemSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_scanner')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'เครื่องอ่านบาร์โค้ด\n(Scanner)',
                  icon: Icons.qr_code_scanner,
                  color: Colors.blueGrey,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const BarcodeSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_expenses')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'จัดการค่าใช้จ่าย\n(Expenses)',
                  icon: Icons.money_off,
                  color: Colors.redAccent,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ExpenseManagementScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_connection')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'การเชื่อมต่อ\n(Connection)',
                  icon: Icons.cloud_sync,
                  color: Colors.teal,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const ConnectionSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'settings_backup')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'จัดการข้อมูล\n(Backup & DB)',
                  icon: Icons.storage,
                  color: Colors.brown,
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const BackupSettingsScreen())),
                ));
              }

              if (auth.hasSubPermission('access_tax_documents', 'tax_manage_persons')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'รายชื่อบุคคล (ภาษี)\n(Tax Persons)',
                  icon: Icons.badge_outlined,
                  color: Colors.indigo,
                  onTap: () => TaxPersonsManagerDialog.show(context),
                ));
              }

              if (auth.hasSubPermission('access_settings_menu', 'audit_log')) {
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'Log ระบบ\n(System Log)',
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
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'จัดการน้ำมัน\n(Fuel & Vehicles)',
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
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'จัดการของรางวัล\n(Rewards Backend)',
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
                menuItems.add(_buildMenuCard(
                  context,
                  label: 'แสกนลายนิ้วมือ\n(Fingerprint)',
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

              return GridView.count(
                crossAxisCount: 5,
                crossAxisSpacing: 20,
                mainAxisSpacing: 20,
                childAspectRatio: 1.3,
                children: menuItems,
              );
            },
          )),
    );
  }

  Widget _buildMenuCard(
    BuildContext context, {
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    // permissionKey is removed as we filter externally
  }) {
    // Only accessible items reach here, so we display them openly.

    return Material(
      color: Colors.white,
      elevation: 4,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: color.withValues(alpha: 0.05),
        splashColor: color.withValues(alpha: 0.1),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: Colors.grey.shade100),
              left: BorderSide(color: Colors.grey.shade100),
              right: BorderSide(color: Colors.grey.shade100),
              bottom: BorderSide(color: color, width: 4),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 48,
                    color: color,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[800],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
