import 'package:pos_desktop/utils/snackbar_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../models/hr/employee_profile.dart';
import '../../../../state/hr/employee_provider.dart';
import '../../../../models/user.dart';
import '../../../../repositories/user_repository.dart';

class EmployeeFormDialog extends ConsumerStatefulWidget {
  final EmployeeProfile? employee;

  const EmployeeFormDialog({super.key, this.employee});

  static void show(BuildContext context, {EmployeeProfile? employee}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => EmployeeFormDialog(employee: employee),
    );
  }

  @override
  ConsumerState<EmployeeFormDialog> createState() => _EmployeeFormDialogState();
}

class _EmployeeFormDialogState extends ConsumerState<EmployeeFormDialog> {
  final _formKey = GlobalKey<FormState>();
  
  // Basic info
  int? _userId;
  String? _firebaseUid;
  late TextEditingController _codeCtrl;
  late TextEditingController _displayNameCtrl;
  late TextEditingController _displayNameEnCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _positionCtrl;
  late TextEditingController _idCardCtrl;
  
  // Settings
  late String _empType;
  late String _wageType;
  late String _payCycle;
  
  // Financials
  late TextEditingController _dailyWageCtrl;
  late TextEditingController _baseSalaryCtrl;
  late TextEditingController _tripRateCtrl;
  
  // Status
  bool _isActive = true;
  bool _isSocialSecurity = true;

  List<User> _systemUsers = [];

  bool _isLoadingUsers = true;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final emp = widget.employee;
    _userId = emp?.userId;
    _firebaseUid = emp?.firebaseUid;
    _codeCtrl = TextEditingController(text: emp?.employeeCode ?? '');
    _displayNameCtrl = TextEditingController(text: emp?.displayName ?? '');
    _displayNameEnCtrl = TextEditingController(text: emp?.displayNameEn ?? '');
    _phoneCtrl = TextEditingController(text: emp?.phone ?? '');
    _positionCtrl = TextEditingController(text: emp?.position ?? '');
    _idCardCtrl = TextEditingController(text: emp?.idCard ?? '');
    String empType = emp?.roleType ?? 'CASHIER';
    if (empType == 'REQUESTER' || empType == 'OFFICE' || empType == 'MAID') {
      empType = 'CASHIER';
    }
    if (!['ADMIN', 'CASHIER', 'DRIVER', 'GAS_STATION', 'HR'].contains(empType)) {
      empType = 'CASHIER';
    }
    _empType = empType;
    
    _wageType = emp?.wageType ?? 'MONTHLY';
    _payCycle = emp?.payCycle ?? 'MONTHLY';
    
    _dailyWageCtrl = TextEditingController(text: emp?.dailyWage.toString() ?? '0');
    _baseSalaryCtrl = TextEditingController(text: emp?.baseSalary.toString() ?? '0');
    _tripRateCtrl = TextEditingController(text: emp?.tripRate.toString() ?? '0');
    
    _isActive = emp?.isActive ?? true;
    _isSocialSecurity = emp?.isSocialSecurity ?? true;
    
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final repo = UserRepository();
      final users = await repo.getAllUsers();
      if (mounted) {
        setState(() {
          _systemUsers = users;
          _isLoadingUsers = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingUsers = false);
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _displayNameCtrl.dispose();
    _displayNameEnCtrl.dispose();
    _phoneCtrl.dispose();
    _positionCtrl.dispose();
    _idCardCtrl.dispose();
    _dailyWageCtrl.dispose();
    _baseSalaryCtrl.dispose();
    _tripRateCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    
    setState(() => _isSaving = true);
    
    try {
      final newEmp = EmployeeProfile(
        id: widget.employee?.id ?? 0,
        userId: _userId,
        firebaseUid: _firebaseUid,
        employeeCode: _codeCtrl.text,
        displayName: _displayNameCtrl.text,
        displayNameEn: _displayNameEnCtrl.text,
        idCard: _idCardCtrl.text.trim(),
        phone: _phoneCtrl.text,
        position: _positionCtrl.text,
        roleType: _empType,
        wageType: _wageType,
        payCycle: _payCycle,
        dailyWage: double.tryParse(_dailyWageCtrl.text) ?? 0,
        baseSalary: double.tryParse(_baseSalaryCtrl.text) ?? 0,
        tripRate: double.tryParse(_tripRateCtrl.text) ?? 0,
        isActive: _isActive,
        isSocialSecurity: _isSocialSecurity,
      );

      if (widget.employee == null) {
        await ref.read(employeeProvider.notifier).create(newEmp);
      } else {
        await ref.read(employeeProvider.notifier).updateEmployee(newEmp);
      }
      
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        SnackbarUtils.showLeft(context, 'Error: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.employee == null ? 'เพิ่มพนักงานใหม่' : 'แก้ไขข้อมูลพนักงาน'),
      content: SizedBox(
        width: 600,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildUserAccountSection(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(
                      controller: _codeCtrl,
                      decoration: const InputDecoration(labelText: 'รหัสพนักงาน', border: OutlineInputBorder()),
                    )),
                    const SizedBox(width: 10),
                    Expanded(child: TextFormField(
                      controller: _displayNameCtrl,
                      decoration: const InputDecoration(labelText: 'ชื่อเล่น', border: OutlineInputBorder()),
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(
                      controller: _displayNameEnCtrl,
                      decoration: const InputDecoration(labelText: 'ชื่อภาษาอังกฤษ (สำหรับเครื่องแสกนนิ้ว)', border: OutlineInputBorder()),
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(
                      controller: _phoneCtrl,
                      decoration: const InputDecoration(labelText: 'เบอร์โทร', border: OutlineInputBorder()),
                    )),
                    const SizedBox(width: 10),
                    Expanded(child: TextFormField(
                      controller: _positionCtrl,
                      decoration: const InputDecoration(labelText: 'ตำแหน่ง', border: OutlineInputBorder()),
                    )),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextFormField(
                      controller: _idCardCtrl,
                      decoration: const InputDecoration(
                        labelText: 'เลขประจำตัวประชาชน (13 หลัก)',
                        hintText: 'สำหรับยื่นนำส่งประกันสังคม (สปส. 1-10)',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      maxLength: 13,
                    )),
                  ],
                ),
                _buildWageSection(),
                const SizedBox(height: 10),
                CheckboxListTile(
                  title: const Text('ยังปฏิบัติงานอยู่ (Active)'),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v ?? true),
                ),
                CheckboxListTile(
                  title: const Text('ส่งเงินสมทบประกันสังคม (ม.33)'),
                  subtitle: const Text(
                    'ติ๊กออกหากเป็นพนักงานชั่วคราว/พาร์ทไทม์ที่ไม่ได้ขึ้นทะเบียน สปส.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  value: _isSocialSecurity,
                  onChanged: (v) => setState(() => _isSocialSecurity = v ?? true),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ยกเลิก'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving ? const CircularProgressIndicator() : const Text('บันทึก'),
        ),
      ],
    );
  }

  Widget _buildUserAccountSection() {
    if (_isLoadingUsers) {
      return const Center(child: CircularProgressIndicator());
    }
    return Builder(
      builder: (context) {
        String? validVal = _userId?.toString();
        bool exists = _systemUsers.any((u) => u.id.toString() == validVal);
        if (!exists) validVal = null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: validVal,
              decoration: const InputDecoration(labelText: 'เชื่อมโยงบัญชีผู้ใช้ในระบบ', border: OutlineInputBorder()),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('-- ไม่เชื่อมโยงบัญชี --'),
                ),
                ..._systemUsers.map((u) {
                  return DropdownMenuItem<String>(
                    value: u.id.toString(),
                    child: Text('💻 ${u.displayName} (${u.role})'),
                  );
                }),
              ],
              onChanged: (v) {
                setState(() {
                  if (v == null) {
                    _userId = null;
                    _firebaseUid = null;
                  } else {
                    _userId = int.tryParse(v);
                    _firebaseUid = null;
                    
                    final localUser = _systemUsers.firstWhere(
                      (u) => u.id == _userId, 
                      orElse: () => User(id: 0, username: '', displayName: '', passwordHash: '', role: '', isActive: true, canViewCostPrice: false, canViewProfit: false)
                    );
                    
                    if (localUser.id != 0 && _displayNameCtrl.text.isEmpty) {
                      _displayNameCtrl.text = localUser.displayName.isNotEmpty ? localUser.displayName : localUser.username;
                    }
                    if (localUser.role == 'DRIVER') {
                      _empType = 'DRIVER';
                    } else if (['ADMIN', 'GAS_STATION', 'HR'].contains(localUser.role)) {
                      _empType = localUser.role;
                    } else {
                      _empType = 'CASHIER';
                    }
                  }
                });
              },
            ),
            if (_userId != null && exists) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('📱 ข้อมูลสำหรับเข้าแอป S-Link:', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                    const SizedBox(height: 5),
                    Text('ชื่อผู้ใช้ (Username): ${_systemUsers.firstWhere((u) => u.id == _userId).username}'),
                    const Text('รหัสผ่าน (Password): (รหัสผ่านชุดเดียวกับในระบบ)'),
                    const SizedBox(height: 5),
                    const Text('หากลืมรหัสผ่าน ให้ไปตั้งค่าใหม่ที่เมนู "ตั้งค่า -> บัญชีผู้ใช้ในระบบ"', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
            ]
          ],
        );
      },

    );
  }

  Widget _buildWageSection() {
    return Column(
      children: [
        const Divider(height: 30),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _empType,
                decoration: const InputDecoration(labelText: 'ประเภทพนักงาน', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'ADMIN', child: Text('ผู้ดูแลร้าน')),
                  DropdownMenuItem(value: 'CASHIER', child: Text('แคชเชียร์ / พนักงานหน้าร้านและแม่บ้าน')),
                  DropdownMenuItem(value: 'DRIVER', child: Text('พนักงานหลังร้าน / คนขับรถ')),
                  DropdownMenuItem(value: 'GAS_STATION', child: Text('พนักงานปั๊ม')),
                  DropdownMenuItem(value: 'HR', child: Text('ฝ่ายบุคคล')),
                ],
                onChanged: (v) => setState(() => _empType = v!),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _wageType,
                decoration: const InputDecoration(labelText: 'รูปแบบการจ้าง', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'MONTHLY', child: Text('รายเดือน')),
                  DropdownMenuItem(value: 'DAILY', child: Text('รายวัน')),
                ],
                onChanged: (v) => setState(() => _wageType = v!),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: TextFormField(
              controller: _baseSalaryCtrl,
              decoration: const InputDecoration(labelText: 'เงินเดือน (สำหรับรายเดือน)', border: OutlineInputBorder()),
              keyboardType: TextInputType.number,
            )),
            const SizedBox(width: 10),
            Expanded(child: TextFormField(
              controller: _dailyWageCtrl,
              decoration: const InputDecoration(labelText: 'ค่าแรงต่อวัน (สำหรับรายวัน)', border: OutlineInputBorder()),
              keyboardType: TextInputType.number,
            )),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _payCycle,
                decoration: const InputDecoration(labelText: 'รอบจ่ายเงิน', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'MONTHLY', child: Text('รายเดือน')),
                  DropdownMenuItem(value: 'WEEKLY', child: Text('รายสัปดาห์')),
                  DropdownMenuItem(value: 'DAILY', child: Text('รายวัน')),
                ],
                onChanged: (v) => setState(() => _payCycle = v!),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: TextFormField(
              controller: _tripRateCtrl,
              decoration: const InputDecoration(labelText: 'ค่าเที่ยว (บาท/เที่ยว)', border: OutlineInputBorder()),
              keyboardType: TextInputType.number,
            )),
          ],
        ),
      ],
    );
  }
}

