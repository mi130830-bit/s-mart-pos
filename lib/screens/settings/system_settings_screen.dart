import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/system/clean_database_service.dart';
import '../../services/alert_service.dart';
import '../../services/settings_service.dart';
import '../../state/auth_provider.dart';
import '../users/user_management_screen.dart';
import '../../widgets/common/custom_buttons.dart';
import '../../widgets/common/confirm_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../services/mysql_service.dart';
import '../../services/firestore_rest_service.dart';

class SystemSettingsScreen extends ConsumerWidget {
  const SystemSettingsScreen({super.key});

  Future<void> _clearAllHrData(BuildContext context) async {
    final confirm = await ConfirmDialog.show(
      context,
      title: 'ยืนยันล้างข้อมูล HR (ทดสอบ)',
      content: 'คุณแน่ใจหรือไม่ว่าต้องการล้างข้อมูลการลงเวลาและการเบิกเงินล่วงหน้าทั้งหมด?\n(ล้างทั้ง MySQL และ Firebase)\n*คำเตือน: โปรดระวังหากใช้งานในระบบจริง',
      isDestructive: true,
      confirmText: 'ล้างข้อมูล',
    );
    if (confirm != true) return;

    if (!context.mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      // 1. Clear MySQL Tables
      await MySQLService().execute('SET FOREIGN_KEY_CHECKS = 0;');
      await MySQLService().execute('TRUNCATE TABLE attendance_log;');
      await MySQLService().execute('TRUNCATE TABLE advance_deduction;');
      await MySQLService().execute('TRUNCATE TABLE advance_payment;');
      await MySQLService().execute('TRUNCATE TABLE leave_request;');
      await MySQLService().execute('SET FOREIGN_KEY_CHECKS = 1;');

      // 2. Clear Firebase Collections
      final att = await FirestoreRestService().getAttendanceLogs();
      if (att.isSuccess && att.data != null) {
        for (var doc in att.data!) {
          final id = doc['name']?.toString().split('/').last;
          if (id != null) await FirestoreRestService.deleteDocument('attendance_logs', id);
        }
      }

      final adv = await FirestoreRestService().getAdvanceMoneyRequests();
      if (adv.isSuccess && adv.data != null) {
        for (var doc in adv.data!) {
          final id = doc['name']?.toString().split('/').last;
          if (id != null) await FirestoreRestService.deleteDocument('advance_money_requests', id);
        }
      }

      if (context.mounted) {
        Navigator.pop(context); // close dialog
        AlertService.show(context: context, message: 'ล้างข้อมูล HR ทั้งหมดเรียบร้อยแล้ว', type: 'success');
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context); // close dialog
        AlertService.show(context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
      }
    }
  }

  Future<void> _showClearOldDataDialog(BuildContext context) async {
    String selectedType = 'SALES'; // SALES, BILLING
    DateTime selectedDate = DateTime.now();
    bool isAll = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text('ล้างข้อมูล (Clear Data)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('เลือกประเภทข้อมูลที่ต้องการลบ:'),
                DropdownButton<String>(
                  value: selectedType,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(
                        value: 'SALES', child: Text('ยอดขาย (Sales / Orders)')),
                    DropdownMenuItem(
                        value: 'BILLING',
                        child: Text('เอกสารวางบิล/ลูกหนี้ (Billing)')),
                  ],
                  onChanged: (v) => setState(() => selectedType = v!),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  title: const Text('ลบทั้งหมด (ไม่จำกัดที่วันที่)'),
                  value: isAll,
                  onChanged: (v) => setState(() => isAll = v!),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
                if (!isAll) ...[
                  const Text('ลบข้อมูลที่เก่ากว่าหรือเท่ากับวันที่:'),
                  ListTile(
                    title: Text('${selectedDate.toLocal()}'.split(' ')[0]),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setState(() => selectedDate = picked);
                    },
                  ),
                ],
                Text(
                    isAll
                        ? 'หมายเหตุ: ข้อมูลประเภทนี้จะถูกลบทั้งหมดถาวร'
                        : 'หมายเหตุ: ข้อมูลที่เลือกถึงวันที่กำหนดจะถูกลบถาวร',
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('ยกเลิก')),
              CustomButton(
                label: 'ลบข้อมูล',
                type: ButtonType.danger,
                onPressed: () async {
                  Navigator.pop(ctx);
                  _confirmAndExecuteClear(
                      context, selectedType, selectedDate, isAll);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmAndExecuteClear(
      BuildContext context, String type, DateTime date, bool isAll) async {
    final dateStr = '${date.toLocal()}'.split(' ')[0];
    final title = isAll ? 'ยืนยันการลบทิ้งทั้งหมด?' : 'ยืนยันการลบ?';
    final content = isAll
        ? 'คุณต้องการลบข้อมูล $type ทั้งหมดออกจากระบบใช่หรือไม่?'
        : 'คุณต้องการลบข้อมูล $type \nที่เก่ากว่าหรือเท่ากับวันที่ $dateStr ใช่หรือไม่?';

    final confirm = await ConfirmDialog.show(
      context,
      title: title,
      content: content,
      isDestructive: true,
      confirmText: 'ยืนยัน',
    );

    if (confirm == true && context.mounted) {
      try {
        int count = 0;
        final service = CleanDatabaseService();
        if (type == 'SALES') {
          count = await service.deleteOldSales(date, isAll: isAll);
        } else {
          count = await service.deleteOldBilling(date, isAll: isAll);
        }

        if (context.mounted) {
          AlertService.show(
            context: context,
            message: 'สำเร็จ! ลบข้อมูลไปแล้วจำนวนมาก (affected rows: $count)',
            type: 'success',
          );
        }
      } catch (e) {
        if (context.mounted) {
          AlertService.show(
            context: context,
            message: 'Error: $e',
            type: 'error',
          );
        }
      }
    }
  }

  Future<void> _showFactoryResetDialog(BuildContext context) async {
    final confirmed = await ConfirmDialog.show(
      context,
      title: 'ยืนยันการล้างข้อมูล?',
      content:
          'คำเตือน: การกระทำนี้ไม่สามารถย้อนกลับได้\nข้อมูลทั้งหมดจะถูกลบถาวร (ลูกค้า, สินค้า, ยอดขาย, บัญชี)\n\nคุณแน่ใจหรือไม่?',
      isDestructive: true,
      confirmText: 'ยืนยันลบข้อมูล',
    );

    if (confirmed == true && context.mounted) {
      // Second Confirmation
      final doubleConfirmed = await ConfirmDialog.show(
        context,
        title: 'ยืนยันครั้งสุดท้าย!',
        content: 'ระบบจะลบข้อมูลทั้งหมดจริงๆ \nกรุณากด "ยืนยัน" เพื่อดำเนินการ',
        isDestructive: true,
        confirmText: 'ลบทุกอย่างเดี๋ยวนี้',
      );

      if (doubleConfirmed == true && context.mounted) {
        try {
          await CleanDatabaseService().clearAllData();
          if (context.mounted) {
            AlertService.show(
              context: context,
              message: 'ล้างข้อมูลเรียบร้อยแล้ว',
              type: 'success',
            );
          }
        } catch (e) {
          if (context.mounted) {
            AlertService.show(
              context: context,
              message: 'Error: $e',
              type: 'error',
            );
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final bool canManageUser =
        auth.hasSubPermission('access_settings_menu', 'manage_user');
    final bool canManageSettings =
        auth.hasSubPermission('access_settings_menu', 'manage_settings');

    return Scaffold(
      appBar: AppBar(title: const Text('ระบบและความปลอดภัย (System)')),
      body: (!canManageUser && !canManageSettings)
          ? const Center(
              child: Text(
                'ยังไม่ได้รับสิทธิ์เข้าถึงหัวข้อย่อยในระบบและความปลอดภัย',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (canManageUser) ...[
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading:
                              const Icon(Icons.lock_person, color: Colors.red),
                          title:
                              const Text('จัดการผู้ใช้งาน (User Management)'),
                          subtitle: const Text(
                              'เพิ่ม/ลบ พนักงาน, เปลี่ยนรหัสผ่าน Admin'),
                          trailing:
                              const Icon(Icons.arrow_forward_ios, size: 16),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const UserManagementScreen()),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (canManageSettings) ...[
                  const Text('การตั้งค่าความปลอดภัย (Security)',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: Colors.grey)),
                  const SizedBox(height: 10),
                  const Card(
                    child: SecuritySettingsWidget(),
                  ),
                  const SizedBox(height: 20),
                  const Text('พื้นที่อันตราย (Dangerous Zone)',
                      style: TextStyle(
                          fontWeight: FontWeight.bold, color: Colors.red)),
                  const SizedBox(height: 10),
                  Card(
                    color: Colors.red.shade50,
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.delete_sweep,
                              color: Colors.orange),
                          title: const Text(
                              'ลบข้อมูลเก่าตามช่วงเวลา (Clear Old Data)',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'เลือกลบยอดขายหรือบิลเก่ากว่าวันที่กำหนด'),
                          onTap: () => _showClearOldDataDialog(context),
                        ),
                        const Divider(),
                        ListTile(
                          leading:
                              const Icon(Icons.person_off, color: Colors.red),
                          title: const Text(
                              'ล้างข้อมูล HR ทั้งหมด (HR Data Reset)',
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'ล้างข้อมูลเข้างานและเบิกเงินล่วงหน้าทั้งหมดเพื่อทดสอบระบบ'),
                          onTap: () => _clearAllHrData(context),
                        ),
                        const Divider(),
                        ListTile(
                          leading: const Icon(Icons.delete_forever,
                              color: Colors.red),
                          title: const Text('ล้างข้อมูลทั้งหมด (Factory Reset)',
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold)),
                          subtitle: const Text(
                              'ลบข้อมูลลูกค้า, สินค้า, ยอดขาย และบัญชีทั้งหมด'),
                          onTap: () => _showFactoryResetDialog(context),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 40),
                ],
                FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snapshot) {
                    if (snapshot.hasData) {
                      final info = snapshot.data!;
                      return Center(
                        child: Text(
                          'Version ${info.version} (Build ${info.buildNumber})',
                          style: const TextStyle(color: Colors.grey),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                const SizedBox(height: 20),
              ],
            ),
    );
  }
}

class SecuritySettingsWidget extends StatefulWidget {
  const SecuritySettingsWidget({super.key});

  @override
  State<SecuritySettingsWidget> createState() => _SecuritySettingsWidgetState();
}

class _SecuritySettingsWidgetState extends State<SecuritySettingsWidget> {
  bool _requireVoid = false;
  bool _requireStockAdjust = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  void _loadSettings() {
    final settings = SettingsService();
    setState(() {
      _requireVoid = settings.requireAdminForVoid;
      _requireStockAdjust = settings.requireAdminForStockAdjust;
    });
  }

  Future<void> _toggleVoid(bool value) async {
    setState(() => _requireVoid = value);
    await SettingsService().set('require_admin_for_void', value);
  }

  Future<void> _toggleStockAdjust(bool value) async {
    setState(() => _requireStockAdjust = value);
    await SettingsService().set('require_admin_for_stock_adjust', value);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('บังคับรหัสผ่านเมื่อลบบิล (Void Bill)'),
            subtitle: const Text('ต้องใช้รหัส Admin เพื่อลบบิลขาย'),
            value: _requireVoid,
            onChanged: _toggleVoid,
            secondary: const Icon(Icons.lock_outline, color: Colors.orange),
          ),
          const Divider(),
          SwitchListTile(
            title: const Text('บังคับรหัสผ่านแก้สต็อก (Stock Adjust & Edit)'),
            subtitle: const Text(
                'ต้องใช้รหัส Admin เพื่อปรับปรุงยอดสต็อก หรือแก้ไขจำนวนในหน้าสินค้า'),
            value: _requireStockAdjust,
            onChanged: _toggleStockAdjust,
            secondary: const Icon(Icons.inventory, color: Colors.blue),
          ),
        ],
      ),
    );
  }
}
