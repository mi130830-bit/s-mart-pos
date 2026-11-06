import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountingPackOptions {
  const AccountingPackOptions(this.statements, this.company);
  final List<File> statements;
  final Map<String, String> company;
}

Future<Map<String, String>> loadAccountingCompany() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('accounting_future_vat_company_v1');
  return saved == null
      ? {}
      : Map<String, String>.from(jsonDecode(saved) as Map);
}

Future<AccountingPackOptions?> showAccountingPackOptions(
        BuildContext context) =>
    showDialog<AccountingPackOptions>(
        context: context, builder: (_) => const _PackOptionsDialog());

class _PackOptionsDialog extends StatefulWidget {
  const _PackOptionsDialog();
  @override
  State<_PackOptionsDialog> createState() => _PackOptionsDialogState();
}

class _PackOptionsDialogState extends State<_PackOptionsDialog> {
  final _fields = <String, TextEditingController>{
    for (final key in [
      'name',
      'taxId',
      'branch',
      'address',
      'companyStart',
      'vatStart'
    ])
      key: TextEditingController(),
  };
  final _statements = <File>[];
  bool _busy = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await loadAccountingCompany();
      if (!mounted) return;
      for (final entry in _fields.entries) {
        entry.value.text = saved[entry.key] ?? '';
      }
    } catch (e) {
      if (mounted) _error = 'อ่านข้อมูลบริษัทไม่สำเร็จ: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
          allowMultiple: true,
          type: FileType.custom,
          allowedExtensions: ['xlsx', 'xls', 'csv']);
      if (!mounted) return;
      for (final file in result?.files ?? <PlatformFile>[]) {
        if (file.path != null && !_statements.any((f) => f.path == file.path)) {
          _statements.add(File(file.path!));
        }
      }
    } catch (e) {
      if (mounted) _error = 'เลือกไฟล์ไม่สำเร็จ: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _continue() async {
    final company = {
      for (final e in _fields.entries) e.key: e.value.text.trim()
    };
    final id = company['taxId']!;
    final branch = company['branch']!;
    if ((id.isNotEmpty && !RegExp(r'^\d{13}$').hasMatch(id)) ||
        (branch.isNotEmpty && !RegExp(r'^\d{5}$').hasMatch(branch))) {
      setState(() => _error =
          'เลขผู้เสียภาษีต้องมี 13 หลัก และรหัสสาขา 5 หลัก (สำนักงานใหญ่ 00000)');
      return;
    }
    for (final key in ['companyStart', 'vatStart']) {
      final value = company[key]!;
      final parsed = DateTime.tryParse(value);
      if (value.isNotEmpty &&
          (parsed == null ||
              !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
              parsed.toIso8601String().substring(0, 10) != value)) {
        setState(
            () => _error = 'วันที่ต้องเป็น ค.ศ. YYYY-MM-DD และเป็นวันที่จริง');
        return;
      }
    }
    if (company['companyStart']!.isNotEmpty &&
        company['vatStart']!.isNotEmpty &&
        company['vatStart']!.compareTo(company['companyStart']!) < 0) {
      setState(() =>
          _error = 'วันที่เริ่ม VAT ของบริษัทต้องไม่ก่อนวันที่เริ่มบริษัท');
      return;
    }
    setState(() => _busy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(
          'accounting_future_vat_company_v1', jsonEncode(company))) {
        throw StateError('บันทึกข้อมูลบริษัทไม่สำเร็จ');
      }
      if (mounted) {
        Navigator.pop(
            context, AccountingPackOptions(List.of(_statements), company));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('เตรียมชุดบัญชีบริษัทจด VAT'),
        content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'ข้อมูลบริษัทแยกจากร้านเดิม เว้นว่างได้ระหว่างเตรียมจดทะเบียน เมื่อระบุวันเริ่มแล้วจะไม่ส่งออกช่วงที่เริ่มก่อนวันนั้น'),
                const Text(
                    'ข้อมูลรายการมาจากฐาน POS ที่โปรแกรมเชื่อมอยู่ ต้องเชื่อมฐานบริษัทใหม่ก่อนใช้เป็นยอดบริษัทจริง หน้านี้ไม่ย้ายหรือสลับฐานข้อมูล'),
                for (final entry in const {
                  'name': 'ชื่อบริษัทตามหนังสือรับรอง',
                  'taxId': 'เลขผู้เสียภาษีบริษัท 13 หลัก',
                  'branch': 'รหัสสาขา (สำนักงานใหญ่ 00000)',
                  'address': 'ที่อยู่บริษัทตามทะเบียน',
                  'companyStart': 'วันที่เริ่มบริษัท (ค.ศ. YYYY-MM-DD)',
                  'vatStart': 'วันที่เริ่ม VAT ตาม ภ.พ.20 (ค.ศ. YYYY-MM-DD)'
                }.entries)
                  Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TextField(
                          controller: _fields[entry.key],
                          enabled: !_busy,
                          decoration: InputDecoration(
                              labelText: entry.value,
                              border: const OutlineInputBorder()))),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.attach_file),
                    label: const Text('แนบ Statement ธนาคาร (Excel/CSV)')),
                const Text(
                    'แนบต้นฉบับเพื่อให้บัญชีกระทบยอด ยังไม่มีการตรวจช่วงวันที่หรือจับคู่รายการอัตโนมัติ'),
                if (_statements.isEmpty)
                  const Text('ยังไม่ได้แนบ Statement',
                      style: TextStyle(color: Colors.deepOrange)),
                for (final file in _statements)
                  ListTile(
                      dense: true,
                      title: Text(file.uri.pathSegments.last),
                      trailing: IconButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _statements.remove(file)),
                          icon: const Icon(Icons.close))),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('ยกเลิก')),
          FilledButton(
              onPressed: _busy ? null : _continue,
              child: Text(_busy ? 'กำลังดำเนินการ...' : 'สร้างชุดเอกสาร'))
        ],
      );
}
