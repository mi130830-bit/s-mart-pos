import 'dart:convert';
import 'package:flutter/material.dart';
import '../../../services/mysql_service.dart';

/// จัดการข้อมูลรายชื่อบุคคลสำหรับระบบภาษี (เก็บใน `system_settings` ของ MySQL)
class TaxPersonStorage {
  static const String settingKey = 'tax_master_persons';

  /// ข้อมูลตั้งต้น 5 ท่าน (ใช้เฉพาะเมื่อใน DB ยังไม่เคยบันทึกมาก่อน)
  static const List<Map<String, String>> defaultSeedPersons = [
    {
      'name': 'นายกิตติพงษ์ สิริอารีย์',
      'role': 'คุณพ่อ (เจ้าของกรรมสิทธิ์ที่ดินและโกดัง)',
      'idCard': '3-6702-00580-92-1',
      'address': '923/1 หมู่ที่ 1 ถ.ชมฐีระเวช ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์',
      'bankName': 'ธนาคารกสิกรไทย',
      'bankAccountNo': '055-2-XXXXX-X',
    },
    {
      'name': 'นางวิไลวรรณ สิริอารีย์',
      'role': 'คุณแม่ (ที่ปรึกษาอาวุโส อายุ 65+ ปี)',
      'idCard': '3-6702-00596-74-7',
      'address': '923/1 หมู่ที่ 1 ถ.ชมฐีระเวช ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์',
      'bankName': 'ธนาคารกสิกรไทย',
      'bankAccountNo': '055-2-XXXXX-X',
    },
    {
      'name': 'นายมิติ สิริอารีย์',
      'role': 'พี่ติ (เจ้าของกรรมสิทธิ์รถขนส่ง)',
      'idCard': '1-6698-00070-76-4',
      'address': '923/1 หมู่ที่ 1 ถ.ชมฐีระเวช ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์',
      'bankName': 'ธนาคารกรุงเทพ',
      'bankAccountNo': '386-4-XXXXX-X',
    },
    {
      'name': 'นางสาวอรพรรณ ยิ้มเปีย',
      'role': 'ที่ปรึกษาฝ่ายการเงินและการค้า',
      'idCard': '1-6401-00077-47-4',
      'address': '2/1 หมู่ที่ 8 ต.บ้านไร่ อ.ศรีสำโรง จ.สุโขทัย',
      'bankName': 'ธนาคารไทยพาณิชย์',
      'bankAccountNo': '512-2-XXXXX-X',
    },
    {
      'name': 'นางสาวณภัทร สิริอารีย์',
      'role': 'เช่าโฟล์คลิฟท์ & ที่ปรึกษาจัดซื้อ',
      'idCard': '1-6099-00155-40-1',
      'address': '923/1 หมู่ที่ 1 ถ.ชมฐีระเวช ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์',
      'bankName': 'ธนาคารกสิกรไทย',
      'bankAccountNo': '055-2-XXXXX-X',
    },
  ];

  static Future<List<Map<String, String>>> loadPersons() async {
    try {
      final rows = await MySQLService().query(
        'SELECT setting_value FROM system_settings WHERE setting_key = :k LIMIT 1',
        {'k': settingKey},
      );
      if (rows.isNotEmpty) {
        final raw = rows.first['setting_value']?.toString() ?? '';
        if (raw.isNotEmpty) {
          final List<dynamic> decoded = jsonDecode(raw);
          return decoded
              .map((e) => Map<String, String>.from(
                  (e as Map).map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))))
              .toList();
        }
      }
      // Seed initial 5 persons into DB if not yet stored
      final seeded = defaultSeedPersons.map((e) => Map<String, String>.from(e)).toList();
      await savePersons(seeded);
      return seeded;
    } catch (e) {
      debugPrint('⚠️ TaxPersonStorage.loadPersons fallback: $e');
      return defaultSeedPersons.map((e) => Map<String, String>.from(e)).toList();
    }
  }

  static Future<void> savePersons(List<Map<String, String>> persons) async {
    final encoded = jsonEncode(persons);
    await MySQLService().execute('''
      INSERT INTO system_settings (setting_key, setting_value, updatedAt)
      VALUES (:k, :v, NOW())
      ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value), updatedAt = NOW()
    ''', {'k': settingKey, 'v': encoded});
  }
}

class TaxPersonsManagerDialog extends StatefulWidget {
  const TaxPersonsManagerDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const TaxPersonsManagerDialog(),
    );
  }

  @override
  State<TaxPersonsManagerDialog> createState() =>
      _TaxPersonsManagerDialogState();
}

class _TaxPersonsManagerDialogState extends State<TaxPersonsManagerDialog> {
  List<Map<String, String>> _persons = [];
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final list = await TaxPersonStorage.loadPersons();
    if (!mounted) return;
    setState(() {
      _persons = list;
      _isLoading = false;
    });
  }

  Future<void> _persist() async {
    setState(() => _isSaving = true);
    try {
      await TaxPersonStorage.savePersons(_persons);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openForm({int? editIndex}) async {
    final existing = editIndex != null ? _persons[editIndex] : null;
    final nameCtrl = TextEditingController(text: existing?['name'] ?? '');
    final roleCtrl = TextEditingController(text: existing?['role'] ?? '');
    final idCtrl = TextEditingController(text: existing?['idCard'] ?? '');
    final addrCtrl = TextEditingController(text: existing?['address'] ?? '');
    final bankCtrl = TextEditingController(text: existing?['bankName'] ?? '');
    final accCtrl =
        TextEditingController(text: existing?['bankAccountNo'] ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(editIndex == null ? '➕ เพิ่มรายชื่อบุคคล (ภาษี)' : '✏️ แก้ไขข้อมูลบุคคล'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อ-นามสกุล (มีคำนำหน้า)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: roleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'บทบาท / ตำแหน่ง',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(
                    labelText: 'เลขบัตรประชาชน (13 หลัก)',
                    hintText: 'x-xxxx-xxxxx-xx-x',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addrCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'ที่อยู่ตามบัตรประชาชน',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: bankCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ธนาคาร',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: accCtrl,
                        decoration: const InputDecoration(
                          labelText: 'เลขที่บัญชี',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.save),
            label: const Text('บันทึก'),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
          ),
        ],
      ),
    );

    if (saved == true) {
      final entry = {
        'name': nameCtrl.text.trim(),
        'role': roleCtrl.text.trim(),
        'idCard': idCtrl.text.trim(),
        'address': addrCtrl.text.trim(),
        'bankName': bankCtrl.text.trim(),
        'bankAccountNo': accCtrl.text.trim(),
      };
      setState(() {
        if (editIndex == null) {
          _persons.add(entry);
        } else {
          _persons[editIndex] = entry;
        }
      });
      await _persist();
    }

    nameCtrl.dispose();
    roleCtrl.dispose();
    idCtrl.dispose();
    addrCtrl.dispose();
    bankCtrl.dispose();
    accCtrl.dispose();
  }

  Future<void> _deleteAt(int index) async {
    final name = _persons[index]['name'] ?? '';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบรายชื่อ'),
        content: Text('ต้องการลบ "$name" ออกจากรายชื่อบุคคล (ภาษี) หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ลบ', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      setState(() => _persons.removeAt(index));
      await _persist();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.badge_outlined, color: Colors.indigo),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('จัดการรายชื่อบุคคล & บัตรประชาชน (ภาษี)'),
          ),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : () => _openForm(),
            icon: const Icon(Icons.person_add, size: 18),
            label: const Text('เพิ่มบุคคล'),
          ),
        ],
      ),
      content: SizedBox(
        width: 720,
        height: 480,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _persons.isEmpty
                ? const Center(child: Text('ยังไม่มีรายชื่อบุคคล กด "เพิ่มบุคคล" เพื่อเริ่มต้น'))
                : ListView.separated(
                    itemCount: _persons.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final p = _persons[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.indigo.shade50,
                          child: Text('${index + 1}',
                              style: TextStyle(
                                  color: Colors.indigo.shade800,
                                  fontWeight: FontWeight.bold)),
                        ),
                        title: Text(
                          '${p['name'] ?? ''}  ${(p['role'] ?? '').isNotEmpty ? "• ${p['role']}" : ""}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          'บัตร ปชช: ${p['idCard'] ?? '-'}  |  ที่อยู่: ${p['address'] ?? '-'}\n'
                          'บัญชี: ${p['bankName'] ?? '-'} (${p['bankAccountNo'] ?? '-'})',
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              tooltip: 'แก้ไข',
                              onPressed: _isSaving
                                  ? null
                                  : () => _openForm(editIndex: index),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red),
                              tooltip: 'ลบ',
                              onPressed:
                                  _isSaving ? null : () => _deleteAt(index),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
      ),
      actions: [
        if (_isSaving)
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('ปิดหน้าต่าง'),
        ),
      ],
    );
  }
}
