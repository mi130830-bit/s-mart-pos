import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/user.dart';

import '../services/firebase_service.dart';
import '../services/mysql_service.dart';
import '../services/api_service.dart';
import 'package:dbcrypt/dbcrypt.dart';
import '../repositories/activity_repository.dart';

class PermissionItem {
  final String key;
  final String label;
  final bool defaultForNewUser;

  const PermissionItem({
    required this.key,
    required this.label,
    this.defaultForNewUser = false,
  });
}

class PermissionGroup {
  final String parentKey;
  final String title;
  final String description;
  final List<PermissionItem> children;
  final bool defaultForNewUser;

  const PermissionGroup({
    required this.parentKey,
    required this.title,
    required this.description,
    required this.children,
    this.defaultForNewUser = false,
  });
}

const List<PermissionGroup> kAppPermissionGroups = [
  PermissionGroup(
    parentKey: 'menu_pos',
    title: '1. หน้าขาย (POS)',
    description: 'เข้าหน้าจอคิดเงินขายสินค้าหน้าร้านและสิทธิ์การทำรายการขาย',
    defaultForNewUser: true,
    children: [
      PermissionItem(key: 'sale', label: 'ขายสินค้า / คิดเงิน', defaultForNewUser: true),
      PermissionItem(key: 'pos_discount', label: 'ทำส่วนลด'),
      PermissionItem(key: 'void_item', label: 'ลบรายการ (Item)', defaultForNewUser: true),
      PermissionItem(key: 'void_bill', label: 'ยกเลิกบิล'),
      PermissionItem(key: 'open_drawer', label: 'เปิดลิ้นชัก', defaultForNewUser: true),
      PermissionItem(key: 'issue_tax_invoice', label: 'ออกใบกำกับภาษีเต็มรูป'),
      PermissionItem(key: 'view_cost', label: 'ดูต้นทุน'),
      PermissionItem(key: 'view_profit', label: 'ดูกำไร/ยอด'),
    ],
  ),
  PermissionGroup(
    parentKey: 'manage_stock',
    title: '2. สินค้า/คลัง (เมนูสินค้า/คลัง)',
    description: 'เข้าเมนูสินค้า/คลัง และเลือกการ์ดย่อยที่อนุญาตให้ใช้งาน',
    defaultForNewUser: true,
    children: [
      PermissionItem(key: 'manage_product', label: 'การ์ด: รายการสินค้า'),
      PermissionItem(key: 'stock_alert', label: 'การ์ด: แจ้งของหมด/แจ้งซ่อม', defaultForNewUser: true),
      PermissionItem(key: 'receive_stock', label: 'การ์ด: รับเข้าสินค้า'),
      PermissionItem(key: 'return_stock', label: 'การ์ด: รับคืนสินค้า'),
      PermissionItem(key: 'adjust_stock', label: 'การ์ด: เช็ค/ปรับสต็อก'),
      PermissionItem(key: 'stock_write_off_claims', label: 'การ์ด: ตัดใช้เอง/ชำรุด/รอเคลม'),
      PermissionItem(key: 'view_stock_card', label: 'การ์ด: ความเคลื่อนไหว (Stock Card)'),
      PermissionItem(key: 'dead_stock', label: 'การ์ด: สินค้าไม่เคลื่อนไหว'),
      PermissionItem(key: 'import_product', label: 'การ์ด: นำเข้าสินค้า (Excel)'),
      PermissionItem(key: 'print_barcode', label: 'การ์ด: พิมพ์บาร์โค้ด', defaultForNewUser: true),
      PermissionItem(key: 'manage_promotions', label: 'การ์ด: โปรโมชัน & ของแถม'),
    ],
  ),
  PermissionGroup(
    parentKey: 'access_customer_menu',
    title: '3. ลูกค้า & ลูกหนี้ (เมนูลูกค้า)',
    description: 'เข้าเมนูลูกค้า และเลือกการ์ดย่อยที่อนุญาตให้ใช้งาน',
    defaultForNewUser: true,
    children: [
      PermissionItem(key: 'manage_customer', label: 'การ์ด: รายชื่อลูกค้า/ลูกหนี้', defaultForNewUser: true),
      PermissionItem(key: 'customer_debt', label: 'การ์ด: รายการลูกหนี้'),
      PermissionItem(key: 'billing_note', label: 'การ์ด: ใบวางบิล'),
      PermissionItem(key: 'import_customer', label: 'การ์ด: นำเข้าข้อมูล (CSV)'),
      PermissionItem(key: 'reset_customer_points', label: 'การ์ด: ล้างคะแนนสะสม'),
    ],
  ),
  PermissionGroup(
    parentKey: 'view_sales_history',
    title: '4. ประวัติการขาย (เมนูประวัติการขาย)',
    description: 'เข้าเมนูประวัติการขาย แท็บรายงาน และการจัดการบิลย้อนหลัง',
    defaultForNewUser: true,
    children: [
      PermissionItem(key: 'dashboard_view_daily', label: 'แท็บ: รายการวันนี้', defaultForNewUser: true),
      PermissionItem(key: 'dashboard_view_summary', label: 'แท็บ: สรุปยอดขาย'),
      PermissionItem(key: 'dashboard_view_trend', label: 'แท็บ: สรุปบัญชีการเงิน/กราฟ'),
      PermissionItem(key: 'dashboard_view_ai', label: 'แท็บ: วิเคราะห์ AI'),
      PermissionItem(key: 'dashboard_view_best_selling', label: 'แท็บ: สินค้าขายดี'),
      PermissionItem(key: 'dashboard_view_returns_audit', label: 'แท็บ: ตรวจสอบการคืน'),
      PermissionItem(key: 'history_view_detail', label: 'ประวัติ: ดูบิล', defaultForNewUser: true),
      PermissionItem(key: 'history_reprint', label: 'ประวัติ: พิมพ์ซ้ำ'),
      PermissionItem(key: 'history_send_delivery', label: 'ประวัติ: ส่งขนส่ง'),
      PermissionItem(key: 'history_send_pickup', label: 'ประวัติ: ส่งหลังร้าน'),
      PermissionItem(key: 'history_edit_customer', label: 'ประวัติ: แก้ไขลูกค้า'),
      PermissionItem(key: 'history_mark_unpaid', label: 'ประวัติ: แก้เป็นค้างจ่าย'),
      PermissionItem(key: 'edit_unpaid_order', label: 'ประวัติ: แก้ไขรายการบิล'),
      PermissionItem(key: 'history_delete_bill', label: 'ประวัติ: ลบบิล'),
    ],
  ),
  PermissionGroup(
    parentKey: 'access_suppliers_menu',
    title: '5. จัดการผู้ขาย (เมนูจัดการผู้ขาย)',
    description: 'เข้าเมนูผู้ขาย (Suppliers) และสร้างใบสั่งซื้อสินค้า (PO)',
    children: [
      PermissionItem(key: 'manage_supplier', label: 'ดู/จัดการรายชื่อผู้ขาย'),
      PermissionItem(key: 'create_po', label: 'สร้างใบสั่งซื้อ (PO)'),
    ],
  ),
  PermissionGroup(
    parentKey: 'view_delivery_report',
    title: '6. ระบบขนส่ง (เมนูขนส่ง)',
    description: 'เข้าเมนูขนส่ง การ์ดติดตามงานส่ง รายงาน และจัดการข้อมูลหลัก',
    children: [
      PermissionItem(key: 'delivery_dashboard', label: 'การ์ด: ติดตามงานส่ง'),
      PermissionItem(key: 'delivery_report', label: 'การ์ด: รายงานขนส่ง'),
      PermissionItem(key: 'delivery_pending', label: 'รอส่ง/กำลังส่ง'),
      PermissionItem(key: 'delivery_report_reminder', label: 'แจ้งเตือนสิ้นเดือน'),
      PermissionItem(key: 'delivery_report_export', label: 'Export ขนส่ง'),
      PermissionItem(key: 'manage_master_data', label: 'จัดการข้อมูลหลัก (Master Data)'),
    ],
  ),
  PermissionGroup(
    parentKey: 'access_hr_menu',
    title: '7. บุคคล (เมนูบุคคล / HR)',
    description: 'เข้าเมนูบุคคล (HR) และเลือกแท็บย่อยที่อนุญาตให้ใช้งาน',
    children: [
      PermissionItem(key: 'hr_summary', label: 'แท็บ: ภาพรวม'),
      PermissionItem(key: 'hr_employees', label: 'แท็บ: พนักงาน'),
      PermissionItem(key: 'hr_attendance', label: 'แท็บ: ลงเวลา (Attendance)'),
      PermissionItem(key: 'hr_leave', label: 'แท็บ: วันลา'),
      PermissionItem(key: 'hr_advance', label: 'แท็บ: เบิกล่วงหน้า'),
      PermissionItem(key: 'hr_payroll', label: 'แท็บ: เงินเดือน (Payroll)'),
    ],
  ),
  PermissionGroup(
    parentKey: 'access_tax_documents',
    title: '8. เอกสารภาษี (เมนูเอกสารภาษี)',
    description: 'เข้าเมนูเอกสารภาษี เลือกการ์ดเอกสาร และศูนย์ส่งออกบัญชีรายหมวด',
    children: [
      PermissionItem(key: 'tax_manage_persons', label: 'จัดการรายชื่อบุคคล (ภาษี)'),
      PermissionItem(key: 'tax_expense_plan', label: 'การ์ด: แผนค่าใช้จ่าย 3 หมวด'),
      PermissionItem(key: 'tax_substitute_receipt', label: 'การ์ด: ใบรับรองแทนใบเสร็จ (บ.ช.111)'),
      PermissionItem(key: 'tax_weekly_payroll', label: 'การ์ด: ใบสำคัญจ่ายค่าแรงรายสัปดาห์'),
      PermissionItem(key: 'tax_po_slip_audit', label: 'การ์ด: ตรวจสลิปสินค้า (PO)'),
      PermissionItem(key: 'tax_export_master_pack', label: 'Export ชุดข้อมูลส่งบัญชี (.ZIP)'),
      PermissionItem(key: 'tax_export_vat_sales', label: 'การ์ด: รายงานภาษีขาย'),
      PermissionItem(key: 'tax_export_vat_purchase', label: 'การ์ด: รายงานภาษีซื้อ'),
      PermissionItem(key: 'tax_export_stock_card', label: 'การ์ด: ความเคลื่อนไหวสต็อก'),
      PermissionItem(key: 'tax_export_ending_inv', label: 'การ์ด: สินค้าคงเหลือปัจจุบัน'),
      PermissionItem(key: 'tax_export_sales_recon', label: 'การ์ด: กระทบยอดรายรับ'),
      PermissionItem(key: 'tax_export_ar_aging', label: 'การ์ด: ลูกหนี้คงค้าง (AR)'),
      PermissionItem(key: 'tax_export_wht_summary', label: 'การ์ด: ภาษีหัก ณ ที่จ่าย (WHT)'),
      PermissionItem(key: 'tax_export_payroll_summary', label: 'การ์ด: เงินเดือน & ประกันสังคม'),
      PermissionItem(key: 'tax_wht_filing', label: 'แท็บ: หัก ณ ที่จ่าย (50 ทวิ & e-Filing)'),
      PermissionItem(key: 'tax_pp30_summary', label: 'แท็บ: สรุป ภ.พ.30 (VAT รายเดือน)'),
    ],
  ),
  PermissionGroup(
    parentKey: 'access_settings_menu',
    title: '9. ตั้งค่าระบบ (เมนูตั้งค่า)',
    description: 'เข้าเมนูตั้งค่าและเลือกการ์ดตั้งค่าย่อยที่อนุญาตให้เข้าถึง',
    children: [
      PermissionItem(key: 'settings_shop_info', label: 'การ์ด: ข้อมูลร้านค้า'),
      PermissionItem(key: 'settings_payment', label: 'การ์ด: การรับเงิน & QR'),
      PermissionItem(key: 'settings_printer', label: 'การ์ด: เครื่องพิมพ์'),
      PermissionItem(key: 'settings_general', label: 'การ์ด: ทั่วไป (VAT)'),
      PermissionItem(key: 'settings_display', label: 'การ์ด: หน้าจอ & ธีม'),
      PermissionItem(key: 'settings_system', label: 'การ์ด: ระบบ & ผู้ใช้'),
      PermissionItem(key: 'manage_user', label: 'จัดการผู้ใช้งาน (พนักงาน)'),
      PermissionItem(key: 'manage_settings', label: 'ความปลอดภัย & ล้างข้อมูล'),
      PermissionItem(key: 'settings_scanner', label: 'การ์ด: เครื่องอ่านบาร์โค้ด'),
      PermissionItem(key: 'settings_expenses', label: 'การ์ด: จัดการค่าใช้จ่าย'),
      PermissionItem(key: 'settings_connection', label: 'การ์ด: การเชื่อมต่อ'),
      PermissionItem(key: 'settings_backup', label: 'การ์ด: จัดการข้อมูล (Backup)'),
      PermissionItem(key: 'audit_log', label: 'การ์ด: Log ระบบ'),
      PermissionItem(key: 'settings_fuel', label: 'การ์ด: จัดการน้ำมัน'),
      PermissionItem(key: 'settings_rewards', label: 'การ์ด: จัดการของรางวัล'),
      PermissionItem(key: 'settings_fingerprint', label: 'การ์ด: แสกนลายนิ้วมือ'),
    ],
  ),
];

bool resolveMenuAccess(
  Map<String, bool> permissions,
  String parentKey, {
  String? role,
  bool canViewProfit = false,
}) {
  if (role == 'ADMIN') return true;
  final bool hasV2Schema = permissions.containsKey('menu_pos');

  if (parentKey == 'manage_stock') {
    if (hasV2Schema) {
      return permissions['manage_stock'] ?? false;
    }
    return true;
  }

  if (permissions.containsKey(parentKey)) {
    return permissions[parentKey] ?? false;
  }

  switch (parentKey) {
    case 'menu_pos':
      return true;
    case 'access_customer_menu':
      return true;
    case 'view_sales_history':
      return canViewProfit || (permissions['view_sales_history'] == true);
    case 'access_suppliers_menu':
      return (permissions['manage_supplier'] == true) ||
          (permissions['create_po'] == true);
    case 'view_delivery_report':
      return permissions['view_delivery_report'] == true;
    case 'access_hr_menu':
      return role == 'HR';
    case 'access_tax_documents':
      return permissions['access_tax_documents'] == true;
    case 'access_settings_menu':
      return permissions['access_settings_menu'] == true;
    default:
      return false;
  }
}

bool resolveSubPermission(
  Map<String, bool> permissions,
  String parentKey,
  String subKey, {
  String? role,
  bool canViewProfit = false,
}) {
  if (role == 'ADMIN') return true;
  if (!resolveMenuAccess(
    permissions,
    parentKey,
    role: role,
    canViewProfit: canViewProfit,
  )) {
    return false;
  }
  if (permissions.containsKey(subKey)) {
    return permissions[subKey] ?? false;
  }
  if (permissions.containsKey('menu_pos')) {
    return false;
  }

  // Backward compatibility for legacy users before 2-level permission keys existed
  switch (subKey) {
    case 'stock_alert':
      return true;
    case 'stock_write_off_claims':
      return (permissions['adjust_stock'] == true) ||
          (permissions['manage_product'] == true);
    case 'manage_promotions':
      return permissions['manage_product'] == true;
    case 'dead_stock':
      return (permissions['view_stock_card'] == true) ||
          (permissions['manage_product'] == true);
    case 'customer_debt':
    case 'reset_customer_points':
      return permissions['manage_customer'] == true;
    case 'dashboard_view_daily':
      return true;
    case 'dashboard_view_returns_audit':
      return false;
    case 'manage_supplier':
      return permissions['access_suppliers_menu'] == true;
    case 'hr_summary':
    case 'hr_employees':
    case 'hr_attendance':
    case 'hr_leave':
    case 'hr_advance':
    case 'hr_payroll':
      return role == 'HR' || permissions['access_hr_menu'] == true;
    case 'tax_manage_persons':
    case 'tax_expense_plan':
    case 'tax_substitute_receipt':
    case 'tax_weekly_payroll':
    case 'tax_po_slip_audit':
    case 'tax_export_master_pack':
    case 'tax_export_vat_sales':
    case 'tax_export_vat_purchase':
    case 'tax_export_stock_card':
    case 'tax_export_ending_inv':
    case 'tax_export_sales_recon':
    case 'tax_export_ar_aging':
    case 'tax_export_wht_summary':
    case 'tax_export_payroll_summary':
    case 'tax_wht_filing':
      return permissions['access_tax_documents'] == true;
    case 'settings_backup':
    case 'settings_rewards':
    case 'settings_fingerprint':
    case 'manage_settings':
      return permissions['settings_system'] == true;
    case 'audit_log':
      return (permissions['audit_log'] == true) ||
          (permissions['settings_system'] == true);
    case 'settings_fuel':
      return permissions['settings_expenses'] == true;
    default:
      return false;
  }
}

Map<String, bool> normalizePermissionsForEditor(
  Map<String, bool> rawPerms, {
  String? role,
  bool canViewProfit = false,
}) {
  final Map<String, bool> normalized = Map<String, bool>.from(rawPerms);
  for (final group in kAppPermissionGroups) {
    final parentEnabled = resolveMenuAccess(
      rawPerms,
      group.parentKey,
      role: role,
      canViewProfit: canViewProfit,
    );
    normalized[group.parentKey] = parentEnabled;
    for (final item in group.children) {
      normalized[item.key] = parentEnabled
          ? resolveSubPermission(
              rawPerms,
              group.parentKey,
              item.key,
              role: role,
              canViewProfit: canViewProfit,
            )
          : false;
    }
  }
  return normalized;
}

Map<String, bool> defaultNewUserPermissions() {
  final Map<String, bool> defaults = {};
  for (final group in kAppPermissionGroups) {
    defaults[group.parentKey] = group.defaultForNewUser;
    for (final item in group.children) {
      defaults[item.key] = group.defaultForNewUser && item.defaultForNewUser;
    }
  }
  return defaults;
}

class AuthState {
  final User? currentUser;
  final bool isLoading;
  final bool isCheckingAuth;
  final bool isSetupRequired;
  final Map<String, bool> permissions;

  AuthState({
    this.currentUser,
    this.isLoading = false,
    this.isCheckingAuth = true,
    this.isSetupRequired = false,
    this.permissions = const {},
  });

  bool get isAuthenticated => currentUser != null;
  bool get isAdmin => currentUser?.role == 'ADMIN';

  bool hasPermission(String key) {
    if (currentUser == null) return false;
    if (currentUser!.role == 'ADMIN') return true; // ✅ Admin overrides all permissions
    if (permissions.containsKey(key)) {
      return permissions[key] ?? false;
    }
    return false;
  }

  bool hasMenuAccess(String parentKey) {
    if (currentUser == null) return false;
    return resolveMenuAccess(
      permissions,
      parentKey,
      role: currentUser!.role,
      canViewProfit: currentUser!.canViewProfit,
    );
  }

  bool hasSubPermission(String parentKey, String subKey) {
    if (currentUser == null) return false;
    return resolveSubPermission(
      permissions,
      parentKey,
      subKey,
      role: currentUser!.role,
      canViewProfit: currentUser!.canViewProfit,
    );
  }

  AuthState copyWith({
    User? currentUser,
    bool? isLoading,
    bool? isCheckingAuth,
    bool? isSetupRequired,
    Map<String, bool>? permissions,
    bool clearUser = false,
  }) {
    return AuthState(
      currentUser: clearUser ? null : (currentUser ?? this.currentUser),
      isLoading: isLoading ?? this.isLoading,
      isCheckingAuth: isCheckingAuth ?? this.isCheckingAuth,
      isSetupRequired: isSetupRequired ?? this.isSetupRequired,
      permissions: permissions ?? this.permissions,
    );
  }
}

final authProvider = AutoDisposeNotifierProvider<AuthNotifier, AuthState>(
  () => AuthNotifier(),
);

class AuthNotifier extends AutoDisposeNotifier<AuthState> {
  final FirebaseService _firebaseService = FirebaseService();

  @override
  AuthState build() {
    ref.keepAlive();
    return AuthState();
  }

  Future<void> tryAutoLogin() async {
    debugPrint('🚀 [Auth] tryAutoLogin started...');
    state = state.copyWith(isCheckingAuth: true);

    try {
      debugPrint('⏳ [Auth] Checking DB Config with 3s timeout...');
      final hasConfig =
          await MySQLService().hasConfig().timeout(const Duration(seconds: 3));
      debugPrint('✅ [Auth] hasConfig result: $hasConfig');

      if (!hasConfig) {
        debugPrint(
            '⚠️ [Auth] No Database Config found. Redirecting to Setup...');
        state = state.copyWith(isSetupRequired: true);
      }
    } catch (e) {
      debugPrint('⚠️ [Auth] Error checking config: $e');
      state = state.copyWith(isSetupRequired: true);
    } finally {
      debugPrint(
          '🏁 [Auth] tryAutoLogin FINISHED. Setting isCheckingAuth = false');
      state = state.copyWith(isCheckingAuth: false);
    }
  }

  Future<Map<String, String>> loadSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString('saved_username') ?? '';
    final password = prefs.getString('saved_password') ?? '';
    return {'username': username, 'password': password};
  }

  Future<bool> login(String username, String password,
      {bool rememberMe = false}) async {
    state = state.copyWith(isLoading: true);
    debugPrint('🔄 AuthNotifier: Starting login via API...');

    try {
      final response = await ApiService().post('/auth/login', {
        'username': username.trim(),
        'password': password.trim(),
      });

      final token = response['token'];
      final userData = response['user'];

      if (token != null && userData != null) {
        await ApiService().setToken(token);

        final currentUser = User.fromJson(userData);
        debugPrint('✅ Login Success (API): ${currentUser.username}');

        Map<String, bool> perms = {};
        if (userData['permissions'] != null) {
          final Map<String, dynamic> permMap = userData['permissions'];
          perms = permMap.map((key, value) => MapEntry(key, value == true));
        }
        debugPrint('🔑 Loaded Permissions: $perms');

        state = state.copyWith(currentUser: currentUser, permissions: perms);

        await _handlePostLogin(username, password, rememberMe);
        return true;
      } else {
        throw Exception('Invalid response from API');
      }
    } catch (e) {
      debugPrint('🔥 Login API Error: $e');
      debugPrint('⚠️ attempting Local DB Login Fallback...');

      final success = await _loginLocally(username, password);
      if (success) {
        await _handlePostLogin(username, password, rememberMe);
      }
      return success;
    } finally {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> _handlePostLogin(
      String username, String password, bool rememberMe) async {
    final prefs = await SharedPreferences.getInstance();
    if (rememberMe) {
      await prefs.setString('saved_username', username);
      await prefs.setString('saved_password', password);
    } else {
      await prefs.remove('saved_username');
      await prefs.remove('saved_password');
    }

    await prefs.remove('last_username');
    await _loginToFirebase();
  }

  Future<bool> _loginLocally(String username, String password) async {
    try {
      final db = MySQLService();
      final results = await db.query(
        'SELECT * FROM user WHERE username = :u',
        {'u': username},
      );

      if (results.isEmpty) {
        debugPrint('❌ Local Login: User not found in DB');
        return false;
      }

      final row = results.first;
      String? dbHash = row['passwordHash']?.toString();
      if (dbHash == null || dbHash.isEmpty) {
        dbHash = row['password_hash']?.toString();
      }
      if (dbHash == null || dbHash.isEmpty) {
        dbHash = row['password']?.toString();
      }

      if (dbHash == null) {
        debugPrint('❌ Local Login: No password found for user');
        return false;
      }

      bool isMatch = false;
      try {
        if (dbHash.startsWith('\$2')) {
          isMatch = DBCrypt().checkpw(password, dbHash);
        } else {
          isMatch = (dbHash == password);
        }
      } catch (e) {
        debugPrint('⚠️ Local Login: Hash Verification Error: $e');
        isMatch = (dbHash == password);
      }

      if (isMatch) {
        debugPrint('✅ Local Login Success: $username');
        
        // Log Activity
        ActivityRepository().log(
          userId: int.tryParse(row['id'].toString()),
          action: row['role'] == 'ADMIN' ? 'ADMIN_LOGIN' : 'USER_LOGIN',
          details: 'User $username logged in locally.',
        );

        final permResults = await db.query(
          'SELECT permissionKey, isAllowed FROM user_permission WHERE userId = :uid',
          {'uid': row['id']},
        );

        final Map<String, bool> perms = {};
        for (var p in permResults) {
          final key = p['permissionKey'].toString();
          final val = p['isAllowed'].toString();
          perms[key] = (val == '1' || val == 'true');
        }

        final currentUser = User.fromJson({
          'id': row['id'],
          'username': row['username'],
          'displayName': row['displayName'] ?? row['username'],
          'passwordHash': dbHash,
          'role': row['role'],
          'isActive': row['isActive'],
          'canViewCostPrice': row['canViewCostPrice'],
          'canViewProfit': row['canViewProfit'],
        });

        state = state.copyWith(
          currentUser: currentUser,
          permissions: perms,
          isLoading: false,
        );
        return true;
      } else {
        debugPrint('❌ Local Login: Password Mismatch');
      }
    } catch (e) {
      debugPrint('🔥 Local Login Critical Error: $e');
    }
    return false;
  }

  void logout() async {
    final oldUser = state.currentUser;
    if (oldUser != null) {
      ActivityRepository().log(
        userId: oldUser.id,
        action: 'LOGOUT',
        details: 'User ${oldUser.username} logged out.',
      );
    }
    
    state = state.copyWith(clearUser: true, permissions: {});
    _firebaseService.stopListener();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('last_username');
  }

  Future<void> _loginToFirebase() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final email = prefs.getString('firebase_auth_email') ?? '';
      final password = prefs.getString('firebase_auth_password') ?? '';

      if (email.isNotEmpty && password.isNotEmpty) {
        debugPrint('☁️ Attempting Firebase Login: $email');
        await fb.FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        debugPrint('✅ Firebase Auth Success');
      } else {
        debugPrint('⚠️ Firebase Auth: No credentials configured in settings.');
      }
    } catch (e) {
      debugPrint('❌ Firebase Auth Error: $e');
    }
  }
}
