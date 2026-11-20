import 'package:flutter/material.dart';
import '../../../models/user.dart' as model;
import '../../../services/alert_service.dart';
import '../../../widgets/common/custom_text_field.dart';
import '../../../widgets/common/custom_buttons.dart';
import '../../../controllers/user_management_controller.dart';
import '../../../state/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UserFormDialog extends ConsumerStatefulWidget {
  final model.User? user;

  const UserFormDialog({
    super.key,
    this.user,
  });

  static void show(BuildContext context, {model.User? user}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => UserFormDialog(user: user),
    );
  }

  @override
  ConsumerState<UserFormDialog> createState() => _UserFormDialogState();
}

class _UserFormDialogState extends ConsumerState<UserFormDialog> {
  late TextEditingController _usernameCtrl;
  late TextEditingController _nameCtrl;
  final TextEditingController _passwordCtrl = TextEditingController();

  late String _selectedRole;
  late bool _isActive;
  
  Map<String, bool> _permissions = {};
  bool _isPermLoading = true;
  bool _isPasswordVisible = false;
  bool _isSaving = false;

  bool get _isEditing => widget.user != null;

  @override
  void initState() {
    super.initState();
    _usernameCtrl = TextEditingController(text: widget.user?.username ?? '');
    _nameCtrl = TextEditingController(text: widget.user?.displayName ?? '');
    
    _selectedRole = widget.user?.role ?? 'CASHIER';
    _isActive = widget.user?.isActive ?? true;

    _loadPermissions();
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _nameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPermissions() async {
    if (_isEditing) {
      final rawPerms = await ref
          .read(userManagementProvider.notifier)
          .loadPermissions(widget.user!.id);
      if (mounted) {
        setState(() {
          _permissions = normalizePermissionsForEditor(
            rawPerms,
            role: widget.user!.role,
            canViewProfit: widget.user!.canViewProfit,
          );
          _isPermLoading = false;
        });
      }
    } else {
      if (mounted) {
        setState(() {
          _isPermLoading = false;
          _permissions = defaultNewUserPermissions();
        });
      }
    }
  }

  void _toggleParentGroup(PermissionGroup group, bool enabled) {
    setState(() {
      _permissions[group.parentKey] = enabled;
      if (!enabled) {
        for (final item in group.children) {
          _permissions[item.key] = false;
        }
      }
    });
  }

  void _setAllChildrenInGroup(PermissionGroup group, bool value) {
    setState(() {
      _permissions[group.parentKey] = true;
      for (final item in group.children) {
        _permissions[item.key] = value;
      }
    });
  }

  Widget _buildPermissionGroupCard(PermissionGroup group) {
    final bool isParentEnabled = _permissions[group.parentKey] ?? false;
    final int selectedCount =
        group.children.where((c) => _permissions[c.key] ?? false).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isParentEnabled
            ? Colors.indigo.shade50.withValues(alpha: 0.35)
            : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isParentEnabled ? Colors.indigo.shade300 : Colors.grey.shade300,
          width: isParentEnabled ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(10),
              bottom: isParentEnabled ? Radius.zero : const Radius.circular(10),
            ),
            onTap: () => _toggleParentGroup(group, !isParentEnabled),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Checkbox(
                    value: isParentEnabled,
                    activeColor: Colors.indigo,
                    onChanged: (v) => _toggleParentGroup(group, v ?? false),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                group.title,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: isParentEnabled
                                      ? Colors.indigo.shade900
                                      : Colors.grey.shade800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: isParentEnabled
                                    ? Colors.indigo.shade100
                                    : Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '$selectedCount/${group.children.length}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: isParentEnabled
                                      ? Colors.indigo.shade800
                                      : Colors.grey.shade600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          group.description,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isParentEnabled) ...[
                    TextButton(
                      onPressed: () => _setAllChildrenInGroup(group, true),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                      ),
                      child: const Text('เลือกทั้งหมด',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                    TextButton(
                      onPressed: () => _setAllChildrenInGroup(group, false),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey.shade700,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                      ),
                      child: const Text('ล้าง',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!isParentEnabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(52, 0, 12, 10),
              child: Row(
                children: [
                  Icon(Icons.lock_outline,
                      size: 14, color: Colors.grey.shade500),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'ติ๊กเลือกหัวข้อใหญ่นี้ก่อน เพื่อเลือกหัวข้อย่อย (${group.children.length} รายการ)',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade600,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(10),
              child: GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                childAspectRatio: 3.3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: group.children
                    .map((item) => _buildPermToggle(item.key, item.label))
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermToggle(String key, String label) {
    bool isAllowed = _permissions[key] ?? false;
    return GestureDetector(
      onTap: () {
        setState(() {
          _permissions[key] = !isAllowed;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: isAllowed ? Colors.blue.shade700 : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: isAllowed ? Colors.blue.shade900 : Colors.grey.shade400),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isAllowed ? Icons.check_box : Icons.check_box_outline_blank,
              size: 16,
              color: isAllowed ? Colors.white : Colors.grey,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: isAllowed ? Colors.white : Colors.black87,
                  fontWeight: isAllowed ? FontWeight.bold : FontWeight.normal,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_usernameCtrl.text.isEmpty || _nameCtrl.text.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณากรอกข้อมูลให้ครบถ้วน',
        type: 'error',
      );
      return;
    }

    setState(() => _isSaving = true);

    final newUser = model.User(
      id: widget.user?.id ?? 0,
      username: _usernameCtrl.text.trim(),
      displayName: _nameCtrl.text.trim(),
      role: _selectedRole,
      passwordHash: '', // handled in controller for new users
      isActive: _isActive,
      canViewCostPrice: _permissions['view_cost'] ?? false,
      canViewProfit: _permissions['view_profit'] ?? false,
    );

    try {
      final success = await ref.read(userManagementProvider.notifier).saveUser(
        isEditing: _isEditing,
        newUser: newUser,
        permissions: _permissions,
        rawPassword: _passwordCtrl.text,
      );

      if (mounted) {
        if (success) {
          Navigator.pop(context);
          AlertService.show(
            context: context,
            message: 'บันทึกข้อมูลเรียบร้อย',
            type: 'success',
          );
        } else {
          AlertService.show(
            context: context,
            message: 'เกิดข้อผิดพลาดในการบันทึกข้อมูล',
            type: 'error',
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'แก้ไขผู้ใช้งาน' : 'เพิ่มผู้ใช้งานใหม่'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 680,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomTextField(
                controller: _usernameCtrl,
                label: 'ชื่อผู้ใช้ (Username)',
                prefixIcon: Icons.person,
                readOnly: _isEditing,
              ),
              const SizedBox(height: 15),
              CustomTextField(
                controller: _nameCtrl,
                label: 'ชื่อ-นามสกุล (Display Name)',
                prefixIcon: Icons.badge,
              ),
              const SizedBox(height: 15),

              if (!_isEditing)
                CustomTextField(
                  controller: _passwordCtrl,
                  obscureText: !_isPasswordVisible,
                  label: 'รหัสผ่าน (Password)',
                  prefixIcon: Icons.key,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _isPasswordVisible ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () {
                      setState(() {
                        _isPasswordVisible = !_isPasswordVisible;
                      });
                    },
                  ),
                ),
              if (!_isEditing) const SizedBox(height: 15),

              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_selectedRole),
                      isExpanded: true,
                      initialValue: _selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'บทบาท (Role)',
                        prefixIcon: Icon(Icons.admin_panel_settings),
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'ADMIN',
                          child: Text('ผู้ดูแลร้าน'),
                        ),
                        DropdownMenuItem(
                          value: 'CASHIER',
                          child: Text('พนักงานหน้าร้านและแม่บ้าน'),
                        ),
                        DropdownMenuItem(
                          value: 'DRIVER',
                          child: Text('พนักงานหลังร้าน / คนขับรถ'),
                        ),
                        DropdownMenuItem(
                          value: 'GAS_STATION',
                          child: Text('พนักงานปั้ม'),
                        ),
                        DropdownMenuItem(
                          value: 'HR',
                          child: Text('ฝ่ายบุคคล'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedRole = val);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: CheckboxListTile(
                      title: const Text('Active'),
                      value: _isActive,
                      onChanged: (val) {
                        if (val != null) setState(() => _isActive = val);
                      },
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              const Divider(),
              const Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'สิทธิ์การเข้าถึงแบบ 2 ระดับ (หัวข้อใหญ่ → หัวข้อย่อย)',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'ต้องติ๊กเลือก "หัวข้อใหญ่" เพื่อเปิดใช้งานเมนูหลักก่อน จึงจะเลือกการ์ด/แท็บย่อยภายในได้',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              if (_isPermLoading)
                const CircularProgressIndicator()
              else
                Column(
                  children: kAppPermissionGroups
                      .map(_buildPermissionGroupCard)
                      .toList(),
                ),
            ],
          ),
        ),
      ),
      actions: [
        CustomButton(
          label: 'ยกเลิก',
          type: ButtonType.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        CustomButton(
          label: _isSaving ? 'กำลังบันทึก...' : 'บันทึก',
          onPressed: _isSaving ? null : _handleSave,
        ),
      ],
    );
  }
}
